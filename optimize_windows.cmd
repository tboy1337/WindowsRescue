@echo off
setlocal EnableExtensions DisableDelayedExpansion
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" >nul 2>&1
if errorlevel 1 (
    echo ERROR: Could not change to %SystemRoot%\System32.
    exit /b 1
)

rem optimize_windows.cmd applies performance tweaks and can undo them.
rem   (no options)      Apply the recommended tweaks.
rem   /undo             Restore every value recorded by earlier runs.
rem   /dryrun           Show what would change; write nothing.
rem   /norestorepoint   Skip the system restore point.
rem   /nopause          Do not wait for a key press at the end.
rem   /noelevate        Fail instead of asking for administrator rights.
rem   /mouse /cpu /sysmain /tdr /all
rem   /help             Show this help.
set "OPTWIN_PSEXE=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if defined PROCESSOR_ARCHITEW6432 if exist "%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe" set "OPTWIN_PSEXE=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
set "OPTWIN_SELF=%~f0"
set "OPTWIN_ARGS=%*"

if defined WINDOWSRESCUE_EXTRACT (
    set "WR_PS1=%WINDOWSRESCUE_EXTRACT%"
) else (
    set "WR_PS1=%TEMP%\windowsrescue_optimize_%RANDOM%_%RANDOM%.ps1"
)
call :write_ps1
if errorlevel 1 exit /b 1
if defined WINDOWSRESCUE_EXTRACT exit /b 0

"%OPTWIN_PSEXE%" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "%WR_PS1%"
set "RC=%ERRORLEVEL%"
del /f /q "%WR_PS1%" >nul 2>&1
exit /b %RC%

:write_ps1
setlocal DisableDelayedExpansion
(
echo(Set-StrictMode -Version 2.0
echo($ErrorActionPreference = 'Stop'
echo(
echo(# ----------------------------------------------------------------------------
echo(# Constants and script state
echo(# ----------------------------------------------------------------------------
echo($script:Version = '2.0.0'
echo($script:AppDir = Join-Path -Path $env:ProgramData -ChildPath 'WindowsPerformanceTweaks'
echo($script:BaselineFile = Join-Path -Path $script:AppDir -ChildPath 'baseline.json'
echo($script:RestorePointName = 'Before Windows performance tweaks'
echo($script:PowerCfg = Join-Path -Path $env:SystemRoot -ChildPath 'System32\powercfg.exe'
echo(
echo($script:GuidSubUsb = '2a737441-1930-4402-8d77-b2bebba308a3'
echo($script:GuidUsbSelectiveSuspend = '48e6b7a6-50f5-4782-a5d4-53bb8f07e226'
echo($script:GuidSubProcessor = '54533251-82be-4824-96c1-47b60b740d00'
echo($script:GuidProcThrottleMin = '893dee8e-2bef-41e0-89c6-b55d0929964c'
echo(
echo($script:LogFile = $null
echo($script:Results = New-Object -TypeName 'System.Collections.Generic.List[object]'
echo($script:Baseline = New-Object -TypeName 'System.Collections.Generic.List[object]'
echo($script:PowerSchemesToApply = @{}
echo($script:NeedsRestart = $false
echo($script:NeedsSignOut = $false
echo($script:SkipPause = $false
echo($script:OsBuild = 0
echo($script:RamGb = 0.0
echo($script:IsPortable = $false
echo($script:Mutex = $null
echo($script:MutexHeld = $false
echo($script:ExitCode = 1
echo($script:Opt = $null
echo(
echo(# ----------------------------------------------------------------------------
echo(# Logging and result tracking
echo(# ----------------------------------------------------------------------------
echo(function Write-Log {
echo(    [CmdletBinding(^)]
echo(    param(
echo(        [Parameter(Mandatory^)][ValidateSet('INFO', 'OK', 'SKIP', 'WARN', 'ERROR', 'DRY'^)][string]$Level,
echo(        [Parameter(Mandatory^)][string]$Message
echo(    ^)
echo(    $stamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
echo(    $color = switch ($Level^) {
echo(        'OK' { 'Green' }
echo(        'WARN' { 'Yellow' }
echo(        'ERROR' { 'Red' }
echo(        'DRY' { 'Cyan' }
echo(        'SKIP' { 'DarkGray' }
echo(        default { 'Gray' }
echo(    }
echo(    Write-Host ('[{0,-5}] {1}' -f $Level, $Message^) -ForegroundColor $color
echo(    if ($null -ne $script:LogFile^) {
echo(        try {
echo(            Add-Content -LiteralPath $script:LogFile -Value ('{0} [{1,-5}] {2}' -f $stamp, $Level, $Message^) -Encoding UTF8
echo(        }
echo(        catch {
echo(            $script:LogFile = $null
echo(            Write-Host ('[WARN ] Writing to the log file failed and file logging was turned off: {0}' -f $_.Exception.Message^) -ForegroundColor Yellow
echo(        }
echo(    }
echo(}
echo(
echo(function Add-Result {
echo(    [CmdletBinding(^)]
echo(    param(
echo(        [Parameter(Mandatory^)][string]$Id,
echo(        [Parameter(Mandatory^)][string]$Description,
echo(        [Parameter(Mandatory^)][ValidateSet('Applied', 'Skipped', 'Failed', 'DryRun', 'Restored'^)][string]$Status,
echo(        [string]$Detail = ''
echo(    ^)
echo(    $script:Results.Add([pscustomobject]@{ Id = $Id; Description = $Description; Status = $Status; Detail = $Detail }^)
echo(    $level = switch ($Status^) {
echo(        'Applied' { 'OK' }
echo(        'Restored' { 'OK' }
echo(        'Skipped' { 'SKIP' }
echo(        'DryRun' { 'DRY' }
echo(        default { 'ERROR' }
echo(    }
echo(    $text = if ($Detail^) { '{0} - {1}' -f $Description, $Detail } else { $Description }
echo(    Write-Log -Level $level -Message ('{0}: {1}' -f $Status.ToUpperInvariant(^), $text^)
echo(}
echo(
echo(# ----------------------------------------------------------------------------
echo(# Option parsing
echo(# ----------------------------------------------------------------------------
echo(function ConvertFrom-ArgumentString {
echo(    [CmdletBinding(^)]
echo(    param([AllowEmptyString(^)][AllowNull(^)][string]$Text^)
echo(    $opt = @{
echo(        Undo = $false; DryRun = $false; NoRestorePoint = $false; NoPause = $false; NoElevate = $false
echo(        Help = $false; Mouse = $false; Tdr = $false; SysMain = $false; Cpu = $false; Unknown = @(^)
echo(    }
echo(    if ([string]::IsNullOrWhiteSpace($Text^)^) { return $opt }
echo(    foreach ($token in ($Text -split '\s+'^)^) {
echo(        if ([string]::IsNullOrEmpty($token^)^) { continue }
echo(        switch ($token.TrimStart([char[]]'/-'^).ToLowerInvariant(^)^) {
echo(            'undo' { $opt['Undo'] = $true }
echo(            'dryrun' { $opt['DryRun'] = $true }
echo(            'norestorepoint' { $opt['NoRestorePoint'] = $true }
echo(            'nopause' { $opt['NoPause'] = $true }
echo(            'noelevate' { $opt['NoElevate'] = $true }
echo(            'mouse' { $opt['Mouse'] = $true }
echo(            'cpu' { $opt['Cpu'] = $true }
echo(            'sysmain' { $opt['SysMain'] = $true }
echo(            'tdr' { $opt['Tdr'] = $true }
echo(            'all' { $opt['Mouse'] = $true; $opt['Cpu'] = $true; $opt['SysMain'] = $true; $opt['Tdr'] = $true }
echo(            { $_ -in @('help', 'h', '?'^) } { $opt['Help'] = $true }
echo(            default { $opt['Unknown'] += $token }
echo(        }
echo(    }
echo(    return $opt
echo(}
echo(
echo(function Show-Usage {
echo(    [CmdletBinding(^)]
echo(    param(^)
echo(    $lines = @(
echo(        ('Windows performance tweaks {0}' -f $script:Version^),
echo(        '',
echo(        'Usage: optimize_windows.cmd [options]',
echo(        '  (no options^)      Apply the recommended tweaks.',
echo(        '  /undo             Restore every value recorded by earlier runs.',
echo(        '  /dryrun           Show what would change; write nothing.',
echo(        '  /norestorepoint   Skip the system restore point (built-in /undo still works^).',
echo(        '  /nopause          Do not wait for a key press at the end.',
echo(        '  /noelevate        Fail instead of asking for administrator rights.',
echo(        '  /mouse            Also disable pointer acceleration.',
echo(        '  /cpu              Also set the minimum processor state to 100 percent on AC.',
echo(        '  /sysmain          Also disable SysMain (Superfetch^) on SSD systems.',
echo(        '  /tdr              Also raise the GPU timeout (TDR^) delays.',
echo(        '  /all              Same as /mouse /cpu /sysmain /tdr.',
echo(        '  /help             Show this help.'
echo(    ^)
echo(    foreach ($line in $lines^) { Write-Host $line }
echo(}
echo(
echo(# ----------------------------------------------------------------------------
echo(# Environment helpers
echo(# ----------------------------------------------------------------------------
echo(
echo(function Set-AdminOnlyDirectory {
echo(    [CmdletBinding(^)]
echo(    param([Parameter(Mandatory^)][string]$Path^)
echo(    $acl = New-Object System.Security.AccessControl.DirectorySecurity
echo(    $acl.SetAccessRuleProtection($true, $false^)
echo(    $inherit = [System.Security.AccessControl.InheritanceFlags]'ContainerInherit,ObjectInherit'
echo(    $none = [System.Security.AccessControl.PropagationFlags]::None
echo(    $allow = [System.Security.AccessControl.AccessControlType]::Allow
echo(    $rights = [System.Security.AccessControl.FileSystemRights]::FullControl
echo(    foreach ($sid in @('S-1-5-18', 'S-1-5-32-544'^)^) {
echo(        $id = New-Object System.Security.Principal.SecurityIdentifier $sid
echo(        $rule = New-Object System.Security.AccessControl.FileSystemAccessRule($id, $rights, $inherit, $none, $allow^)
echo(        $acl.AddAccessRule($rule^)
echo(    }
echo(    Set-Acl -LiteralPath $Path -AclObject $acl
echo(}
echo(
echo(function Test-Elevated {
echo(    [CmdletBinding(^)]
echo(    param(^)
echo(    $identity = [Security.Principal.WindowsIdentity]::GetCurrent(^)
echo(    $principal = New-Object -TypeName Security.Principal.WindowsPrincipal -ArgumentList $identity
echo(    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator^)
echo(}
echo(
echo(function Invoke-Native {
echo(    [CmdletBinding(^)]
echo(    param(
echo(        [Parameter(Mandatory^)][string]$FilePath,
echo(        [Parameter(Mandatory^)][string[]]$Arguments
echo(    ^)
echo(    $previous = $ErrorActionPreference
echo(    $ErrorActionPreference = 'Continue'
echo(    try {
echo(        $lines = @(^& $FilePath @Arguments 2^>^&1 ^| ForEach-Object { [string]$_ }^)
echo(        $code = $LASTEXITCODE
echo(    }
echo(    finally {
echo(        $ErrorActionPreference = $previous
echo(    }
echo(    return [pscustomobject]@{ ExitCode = $code; Output = ($lines -join [Environment]::NewLine^) }
echo(}
echo(
echo(function Test-PortableComputer {
echo(    [CmdletBinding(^)]
echo(    param(^)
echo(    $portableTypes = @(8, 9, 10, 11, 12, 14, 18, 21, 30, 31, 32^)
echo(    $desktopTypes = @(3, 4, 5, 6, 7, 13, 15, 16, 17, 23, 24, 35, 36^)
echo(    $types = @(^)
echo(    try {
echo(        $types = @((Get-CimInstance -ClassName Win32_SystemEnclosure -ErrorAction Stop^).ChassisTypes^)
echo(    }
echo(    catch {
echo(        Write-Log -Level WARN -Message ('Could not read the chassis type: {0}' -f $_.Exception.Message^)
echo(    }
echo(    foreach ($type in $types^) {
echo(        if ($portableTypes -contains [int]$type^) { return $true }
echo(    }
echo(    foreach ($type in $types^) {
echo(        if ($desktopTypes -contains [int]$type^) { return $false }
echo(    }
echo(    $battery = @(Get-CimInstance -ClassName Win32_Battery -ErrorAction SilentlyContinue^)
echo(    return ($battery.Count -gt 0^)
echo(}
echo(
echo(function Get-SystemDriveMediaType {
echo(    [CmdletBinding(^)]
echo(    param(^)
echo(    $letter = $env:SystemDrive.TrimEnd(':'^)
echo(    try {
echo(        $partition = Get-Partition -DriveLetter $letter -ErrorAction Stop
echo(        $disk = Get-Disk -Number $partition.DiskNumber -ErrorAction Stop
echo(        $physical = Get-PhysicalDisk -ErrorAction Stop ^| Where-Object { [string]$_.DeviceId -eq [string]$disk.Number } ^| Select-Object -First 1
echo(        if ($null -eq $physical^) { return 'Unknown' }
echo(        return [string]$physical.MediaType
echo(    }
echo(    catch {
echo(        Write-Log -Level WARN -Message ('Could not determine the system drive media type: {0}' -f $_.Exception.Message^)
echo(        return 'Unknown'
echo(    }
echo(}
echo(
echo(function Get-TargetUserSid {
echo(    [CmdletBinding(^)]
echo(    param(^)
echo(    $current = [Security.Principal.WindowsIdentity]::GetCurrent(^).User.Value
echo(    try {
echo(        $userName = (Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop^).UserName
echo(        if (-not [string]::IsNullOrEmpty($userName^)^) {
echo(            $account = New-Object -TypeName Security.Principal.NTAccount -ArgumentList $userName
echo(            $sid = $account.Translate([Security.Principal.SecurityIdentifier]^).Value
echo(            $base = Open-RegistryBase -Hive 'Users'
echo(            try {
echo(                $root = $base.OpenSubKey($sid, $false^)
echo(                if ($null -ne $root^) {
echo(                    $root.Close(^)
echo(                    return $sid
echo(                }
echo(            }
echo(            finally {
echo(                $base.Close(^)
echo(            }
echo(        }
echo(    }
echo(    catch {
echo(        Write-Log -Level WARN -Message ('Could not resolve the signed-in user, using the current account: {0}' -f $_.Exception.Message^)
echo(    }
echo(    return $current
echo(}
echo(
echo(# ----------------------------------------------------------------------------
echo(# Registry primitives (always the 64-bit view, independent of host bitness^)
echo(# ----------------------------------------------------------------------------
echo(function Open-RegistryBase {
echo(    [CmdletBinding(^)]
echo(    param([Parameter(Mandatory^)][ValidateSet('LocalMachine', 'Users'^)][string]$Hive^)
echo(    $hiveEnum = if ($Hive -eq 'Users'^) { [Microsoft.Win32.RegistryHive]::Users } else { [Microsoft.Win32.RegistryHive]::LocalMachine }
echo(    return [Microsoft.Win32.RegistryKey]::OpenBaseKey($hiveEnum, [Microsoft.Win32.RegistryView]::Registry64^)
echo(}
echo(
echo(function Assert-HiveRoot {
echo(    [CmdletBinding(^)]
echo(    param([string]$Hive, [string]$SubKey^)
echo(    if ($Hive -ne 'Users'^) { return }
echo(    $sid = $SubKey.Split('\'^)[0]
echo(    $base = Open-RegistryBase -Hive 'Users'
echo(    try {
echo(        $root = $base.OpenSubKey($sid, $false^)
echo(        if ($null -eq $root^) { throw ('The user registry hive for {0} is not loaded.' -f $sid^) }
echo(        $root.Close(^)
echo(    }
echo(    finally {
echo(        $base.Close(^)
echo(    }
echo(}
echo(
echo(function Get-RegistryValueState {
echo(    [CmdletBinding(^)]
echo(    param([string]$Hive, [string]$SubKey, [string]$Name^)
echo(    $base = Open-RegistryBase -Hive $Hive
echo(    try {
echo(        $key = $base.OpenSubKey($SubKey, $false^)
echo(        if ($null -eq $key^) {
echo(            return [pscustomobject]@{ KeyExists = $false; Existed = $false; Kind = ''; Value = $null }
echo(        }
echo(        try {
echo(            if (@($key.GetValueNames(^)^) -notcontains $Name^) {
echo(                return [pscustomobject]@{ KeyExists = $true; Existed = $false; Kind = ''; Value = $null }
echo(            }
echo(            $kind = $key.GetValueKind($Name^)
echo(            $value = $key.GetValue($Name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames^)
echo(            return [pscustomobject]@{ KeyExists = $true; Existed = $true; Kind = $kind.ToString(^); Value = $value }
echo(        }
echo(        finally {
echo(            $key.Close(^)
echo(        }
echo(    }
echo(    finally {
echo(        $base.Close(^)
echo(    }
echo(}
echo(
echo(function Set-RegistryValueRaw {
echo(    [CmdletBinding(^)]
echo(    param(
echo(        [string]$Hive,
echo(        [string]$SubKey,
echo(        [string]$Name,
echo(        [Microsoft.Win32.RegistryValueKind]$Kind,
echo(        $Value
echo(    ^)
echo(    Assert-HiveRoot -Hive $Hive -SubKey $SubKey
echo(    $base = Open-RegistryBase -Hive $Hive
echo(    try {
echo(        $key = $base.CreateSubKey($SubKey^)
echo(        try {
echo(            $key.SetValue($Name, $Value, $Kind^)
echo(        }
echo(        finally {
echo(            $key.Close(^)
echo(        }
echo(    }
echo(    finally {
echo(        $base.Close(^)
echo(    }
echo(}
echo(
echo(function Remove-RegistryValueRaw {
echo(    [CmdletBinding(^)]
echo(    param([string]$Hive, [string]$SubKey, [string]$Name^)
echo(    Assert-HiveRoot -Hive $Hive -SubKey $SubKey
echo(    $base = Open-RegistryBase -Hive $Hive
echo(    try {
echo(        $key = $base.OpenSubKey($SubKey, $true^)
echo(        if ($null -ne $key^) {
echo(            try {
echo(                $key.DeleteValue($Name, $false^)
echo(            }
echo(            finally {
echo(                $key.Close(^)
echo(            }
echo(        }
echo(    }
echo(    finally {
echo(        $base.Close(^)
echo(    }
echo(}
echo(
echo(function ConvertTo-DWordInt32 {
echo(    [CmdletBinding(^)]
echo(    param([Parameter(Mandatory^)][long]$Value^)
echo(    if ($Value -lt [int]::MinValue -or $Value -gt [uint32]::MaxValue^) {
echo(        throw ('Value {0} is outside the DWORD range.' -f $Value^)
echo(    }
echo(    if ($Value -gt [int]::MaxValue^) { return [int]($Value - 4294967296^) }
echo(    return [int]$Value
echo(}
echo(
echo(# ----------------------------------------------------------------------------
echo(# Baseline (original values^) used by /undo
echo(# ----------------------------------------------------------------------------
echo(function Import-Baseline {
echo(    [CmdletBinding(^)]
echo(    param(^)
echo(    $script:Baseline = New-Object -TypeName 'System.Collections.Generic.List[object]'
echo(    if (-not (Test-Path -LiteralPath $script:BaselineFile^)^) { return }
echo(    try {
echo(        $document = [IO.File]::ReadAllText($script:BaselineFile^) ^| ConvertFrom-Json
echo(        foreach ($item in @($document.Items^)^) { $script:Baseline.Add($item^) }
echo(    }
echo(    catch {
echo(        throw ('The baseline file {0} is unreadable ({1}^). It was left untouched; repair or move it before running again.' -f $script:BaselineFile, $_.Exception.Message^)
echo(    }
echo(}
echo(
echo(function Save-Baseline {
echo(    [CmdletBinding(^)]
echo(    param(^)
echo(    # @^(^) on a generic List throws under Set-StrictMode 2 in Windows PowerShell 5.1.
echo(    $items = @(foreach ($item in $script:Baseline^) { $item }^)
echo(    $document = [ordered]@{
echo(        Version  = 1
echo(        Updated  = (Get-Date^).ToString('o'^)
echo(        Computer = $env:COMPUTERNAME
echo(        Items    = $items
echo(    }
echo(    $json = ConvertTo-Json -InputObject $document -Depth 6
echo(    $temporary = $script:BaselineFile + '.tmp'
echo(    [IO.File]::WriteAllText($temporary, $json, (New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $false^)^)
echo(    Move-Item -LiteralPath $temporary -Destination $script:BaselineFile -Force
echo(}
echo(
echo(function Add-Baseline {
echo(    [CmdletBinding(^)]
echo(    param([Parameter(Mandatory^)][hashtable]$Entry^)
echo(    foreach ($existing in $script:Baseline^) {
echo(        if ($existing.Key -eq $Entry['Key']^) { return }
echo(    }
echo(    $script:Baseline.Add([pscustomobject]$Entry^)
echo(    Save-Baseline
echo(}
echo(
echo(# ----------------------------------------------------------------------------
echo(# Tweak primitives
echo(# ----------------------------------------------------------------------------
echo(function Set-TweakRegistry {
echo(    [CmdletBinding(^)]
echo(    param(
echo(        [Parameter(Mandatory^)][string]$Id,
echo(        [Parameter(Mandatory^)][string]$Description,
echo(        [Parameter(Mandatory^)][ValidateSet('LocalMachine', 'Users'^)][string]$Hive,
echo(        [Parameter(Mandatory^)][string]$SubKey,
echo(        [Parameter(Mandatory^)][string]$Name,
echo(        [Parameter(Mandatory^)][Microsoft.Win32.RegistryValueKind]$Kind,
echo(        [Parameter(Mandatory^)]$Value,
echo(        [switch]$RequireKey
echo(    ^)
echo(    try {
echo(        $desired = if ($Kind -eq [Microsoft.Win32.RegistryValueKind]::DWord^) { ConvertTo-DWordInt32 -Value $Value } else { [string]$Value }
echo(        $current = Get-RegistryValueState -Hive $Hive -SubKey $SubKey -Name $Name
echo(        if ($RequireKey -and -not $current.KeyExists^) {
echo(            Add-Result -Id $Id -Description $Description -Status Skipped -Detail 'registry key is not present on this system'
echo(            return
echo(        }
echo(        if ($current.Existed -and $current.Kind -eq $Kind.ToString(^) -and ([string]$current.Value^) -eq ([string]$desired^)^) {
echo(            Add-Result -Id $Id -Description $Description -Status Skipped -Detail 'already set'
echo(            return
echo(        }
echo(        if ($script:Opt['DryRun']^) {
echo(            Add-Result -Id $Id -Description $Description -Status DryRun -Detail ('would set {0} to {1}' -f $Name, $desired^)
echo(            return
echo(        }
echo(        Add-Baseline -Entry @{
echo(            Key = ('Reg^|{0}^|{1}^|{2}' -f $Hive, $SubKey, $Name^); Type = 'Registry'; Hive = $Hive; SubKey = $SubKey
echo(            Name = $Name; Existed = [bool]$current.Existed; Kind = [string]$current.Kind; Value = $current.Value
echo(        }
echo(        Set-RegistryValueRaw -Hive $Hive -SubKey $SubKey -Name $Name -Kind $Kind -Value $desired
echo(        $after = Get-RegistryValueState -Hive $Hive -SubKey $SubKey -Name $Name
echo(        if (-not $after.Existed -or ([string]$after.Value^) -ne ([string]$desired^)^) {
echo(            throw ('read-back after writing returned {0}' -f $after.Value^)
echo(        }
echo(        Add-Result -Id $Id -Description $Description -Status Applied -Detail ('{0} = {1}' -f $Name, $desired^)
echo(    }
echo(    catch {
echo(        Add-Result -Id $Id -Description $Description -Status Failed -Detail $_.Exception.Message
echo(    }
echo(}
echo(
echo(function Get-ActiveSchemeGuid {
echo(    [CmdletBinding(^)]
echo(    param(^)
echo(    $result = Invoke-Native -FilePath $script:PowerCfg -Arguments @('/getactivescheme'^)
echo(    if ($result.ExitCode -ne 0^) {
echo(        throw ('powercfg /getactivescheme failed (exit {0}^): {1}' -f $result.ExitCode, $result.Output^)
echo(    }
echo(    $match = [regex]::Match($result.Output, '[0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-^){3}[0-9a-fA-F]{12}'^)
echo(    if (-not $match.Success^) { throw ('Could not find the active power scheme GUID in: {0}' -f $result.Output^) }
echo(    return $match.Value.ToLowerInvariant(^)
echo(}
echo(
echo(function Get-PowerSettingIndex {
echo(    [CmdletBinding(^)]
echo(    param([string]$Scheme, [string]$SubGroup, [string]$Setting^)
echo(    $result = Invoke-Native -FilePath $script:PowerCfg -Arguments @('/query', $Scheme, $SubGroup, $Setting^)
echo(    if ($result.ExitCode -ne 0^) { return $null }
echo(    # The last two hex numbers are the current AC and DC indexes; this avoids parsing localized labels.
echo(    $hex = @([regex]::Matches($result.Output, '0x[0-9a-fA-F]+'^)^)
echo(    if ($hex.Count -lt 2^) { return $null }
echo(    return [pscustomobject]@{
echo(        AC = [Convert]::ToInt32($hex[$hex.Count - 2].Value.Substring(2^), 16^)
echo(        DC = [Convert]::ToInt32($hex[$hex.Count - 1].Value.Substring(2^), 16^)
echo(    }
echo(}
echo(
echo(function Set-PowerValue {
echo(    [CmdletBinding(^)]
echo(    param(
echo(        [string]$Scheme,
echo(        [string]$SubGroup,
echo(        [string]$Setting,
echo(        [Parameter(Mandatory^)][ValidateSet('AC', 'DC'^)][string]$Mode,
echo(        [int]$Value
echo(    ^)
echo(    $verb = if ($Mode -eq 'AC'^) { '/setacvalueindex' } else { '/setdcvalueindex' }
echo(    $result = Invoke-Native -FilePath $script:PowerCfg -Arguments @($verb, $Scheme, $SubGroup, $Setting, [string]$Value^)
echo(    if ($result.ExitCode -ne 0^) {
echo(        throw ('powercfg {0} failed (exit {1}^): {2}' -f $verb, $result.ExitCode, $result.Output.Trim(^)^)
echo(    }
echo(}
echo(
echo(function Set-TweakPower {
echo(    [CmdletBinding(^)]
echo(    param(
echo(        [Parameter(Mandatory^)][string]$Id,
echo(        [Parameter(Mandatory^)][string]$Description,
echo(        [Parameter(Mandatory^)][string]$SubGroup,
echo(        [Parameter(Mandatory^)][string]$Setting,
echo(        [Parameter(Mandatory^)][string[]]$Modes,
echo(        [Parameter(Mandatory^)][int]$Value
echo(    ^)
echo(    try {
echo(        $scheme = Get-ActiveSchemeGuid
echo(        $current = Get-PowerSettingIndex -Scheme $scheme -SubGroup $SubGroup -Setting $Setting
echo(        if ($null -eq $current^) {
echo(            Add-Result -Id $Id -Description $Description -Status Skipped -Detail 'this power setting is not exposed on this system'
echo(            return
echo(        }
echo(        foreach ($mode in $Modes^) {
echo(            $resultId = '{0}-{1}' -f $Id, $mode.ToLowerInvariant(^)
echo(            $label = '{0} ({1}^)' -f $Description, $mode
echo(            $currentValue = [int]$current.$mode
echo(            if ($currentValue -eq $Value^) {
echo(                Add-Result -Id $resultId -Description $label -Status Skipped -Detail 'already set'
echo(                continue
echo(            }
echo(            if ($script:Opt['DryRun']^) {
echo(                Add-Result -Id $resultId -Description $label -Status DryRun -Detail ('would change {0} to {1}' -f $currentValue, $Value^)
echo(                continue
echo(            }
echo(            Add-Baseline -Entry @{
echo(                Key = ('Power^|{0}^|{1}^|{2}^|{3}' -f $scheme, $SubGroup, $Setting, $mode^); Type = 'Power'; Scheme = $scheme
echo(                SubGroup = $SubGroup; Setting = $Setting; Mode = $mode; Value = $currentValue
echo(            }
echo(            Set-PowerValue -Scheme $scheme -SubGroup $SubGroup -Setting $Setting -Mode $mode -Value $Value
echo(            $script:PowerSchemesToApply[$scheme] = $true
echo(            $check = Get-PowerSettingIndex -Scheme $scheme -SubGroup $SubGroup -Setting $Setting
echo(            if ($null -eq $check -or [int]$check.$mode -ne $Value^) {
echo(                throw ('read-back of the {0} value did not match' -f $mode^)
echo(            }
echo(            Add-Result -Id $resultId -Description $label -Status Applied -Detail ('{0} -^> {1}' -f $currentValue, $Value^)
echo(        }
echo(    }
echo(    catch {
echo(        Add-Result -Id $Id -Description $Description -Status Failed -Detail $_.Exception.Message
echo(    }
echo(}
echo(
echo(function Invoke-PowerApply {
echo(    [CmdletBinding(^)]
echo(    param(^)
echo(    if ($script:PowerSchemesToApply.Count -eq 0^) { return }
echo(    $active = Get-ActiveSchemeGuid
echo(    foreach ($scheme in @($script:PowerSchemesToApply.Keys^)^) {
echo(        if ($scheme -ne $active^) {
echo(            Write-Log -Level INFO -Message ('Power scheme {0} is not active; its values apply when it is selected.' -f $scheme^)
echo(            continue
echo(        }
echo(        $result = Invoke-Native -FilePath $script:PowerCfg -Arguments @('/setactive', $scheme^)
echo(        if ($result.ExitCode -ne 0^) {
echo(            Add-Result -Id 'power-apply' -Description 'Re-activate the power scheme' -Status Failed -Detail ('exit {0}: {1}' -f $result.ExitCode, $result.Output.Trim(^)^)
echo(        }
echo(        else {
echo(            Write-Log -Level INFO -Message 'Power scheme re-activated so the new values take effect.'
echo(        }
echo(    }
echo(    $script:PowerSchemesToApply = @{}
echo(}
echo(
echo(function Set-ServiceStartMode {
echo(    [CmdletBinding(^)]
echo(    param(
echo(        [Parameter(Mandatory^)][string]$Name,
echo(        [Parameter(Mandatory^)][ValidateSet('auto', 'delayed-auto', 'demand', 'disabled'^)][string]$Mode
echo(    ^)
echo(    $sc = Join-Path -Path $env:SystemRoot -ChildPath 'System32\sc.exe'
echo(    $result = Invoke-Native -FilePath $sc -Arguments @('config', $Name, 'start=', $Mode^)
echo(    if ($result.ExitCode -ne 0^) {
echo(        throw ('sc.exe config failed (exit {0}^): {1}' -f $result.ExitCode, $result.Output.Trim(^)^)
echo(    }
echo(}
echo(
echo(# ----------------------------------------------------------------------------
echo(# System restore point
echo(# ----------------------------------------------------------------------------
echo(function Get-LatestRestoreSequence {
echo(    [CmdletBinding(^)]
echo(    param(^)
echo(    try {
echo(        $points = @(Get-ComputerRestorePoint -ErrorAction Stop^)
echo(        if ($points.Count -eq 0^) { return 0 }
echo(        return [int](($points ^| Measure-Object -Property SequenceNumber -Maximum^).Maximum^)
echo(    }
echo(    catch {
echo(        return 0
echo(    }
echo(}
echo(
echo(function New-TweakRestorePoint {
echo(    [CmdletBinding(^)]
echo(    param(^)
echo(    if ($null -eq (Get-Command -Name Checkpoint-Computer -ErrorAction SilentlyContinue^)^) {
echo(        throw 'Checkpoint-Computer is not available on this system.'
echo(    }
echo(    $subKey = 'SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
echo(    $name = 'SystemRestorePointCreationFrequency'
echo(    $original = Get-RegistryValueState -Hive 'LocalMachine' -SubKey $subKey -Name $name
echo(    $before = Get-LatestRestoreSequence
echo(    try {
echo(        # Windows silently skips a new restore point when one exists from the last 24 hours unless this is 0.
echo(        Set-RegistryValueRaw -Hive 'LocalMachine' -SubKey $subKey -Name $name -Kind DWord -Value 0
echo(        Checkpoint-Computer -Description $script:RestorePointName -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop ^| Out-Null
echo(    }
echo(    finally {
echo(        if ($original.Existed^) {
echo(            Set-RegistryValueRaw -Hive 'LocalMachine' -SubKey $subKey -Name $name -Kind DWord -Value ([int]$original.Value^)
echo(        }
echo(        else {
echo(            Remove-RegistryValueRaw -Hive 'LocalMachine' -SubKey $subKey -Name $name
echo(        }
echo(    }
echo(    $after = Get-LatestRestoreSequence
echo(    if ($after -le $before^) {
echo(        throw 'Checkpoint-Computer finished without an error but no new restore point was recorded.'
echo(    }
echo(    return $after
echo(}
echo(
echo(# ----------------------------------------------------------------------------
echo(# Tweak steps
echo(# ----------------------------------------------------------------------------
echo(function Invoke-StepGpuScheduling {
echo(    [CmdletBinding(^)]
echo(    param(^)
echo(    if ($script:OsBuild -lt 19041^) {
echo(        Add-Result -Id 'hags' -Description 'Hardware-accelerated GPU scheduling' -Status Skipped -Detail ('needs Windows 10 version 2004 (build 19041^) or later; this is build {0}' -f $script:OsBuild^)
echo(        return
echo(    }
echo(    Set-TweakRegistry -Id 'hags' -Description 'Hardware-accelerated GPU scheduling (HwSchMode = 2^)' -Hive LocalMachine `
echo(        -SubKey 'SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name 'HwSchMode' -Kind DWord -Value 2
echo(    Write-Log -Level INFO -Message 'GPU scheduling only takes effect when the GPU and driver support it (WDDM 2.7 or later^).'
echo(    $script:NeedsRestart = $true
echo(}
echo(
echo(function Invoke-StepMmcss {
echo(    [CmdletBinding(^)]
echo(    param(^)
echo(    $profileKey = 'SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'
echo(    Set-TweakRegistry -Id 'network-throttling' -Description 'Disable multimedia network throttling (NetworkThrottlingIndex^)' -Hive LocalMachine `
echo(        -SubKey $profileKey -Name 'NetworkThrottlingIndex' -Kind DWord -Value 4294967295
echo(    Set-TweakRegistry -Id 'system-responsiveness' -Description 'Reserve 10 percent CPU for background tasks (SystemResponsiveness^)' -Hive LocalMachine `
echo(        -SubKey $profileKey -Name 'SystemResponsiveness' -Kind DWord -Value 10
echo(    # Microsoft documents GPU Priority as unused and treats Priority as 2 whenever the category is High, so only the category is set.
echo(    Set-TweakRegistry -Id 'games-scheduling' -Description 'Games task scheduling category High (MMCSS^)' -Hive LocalMachine `
echo(        -SubKey ($profileKey + '\Tasks\Games'^) -Name 'Scheduling Category' -Kind String -Value 'High' -RequireKey
echo(}
echo(
echo(function Invoke-StepNicPower {
echo(    [CmdletBinding(^)]
echo(    param(^)
echo(    $description = 'Network adapter power saving off'
echo(    if ($script:IsPortable^) {
echo(        Add-Result -Id 'nic-power' -Description $description -Status Skipped -Detail 'portable computer detected; adapter power saving is kept to protect battery life'
echo(        return
echo(    }
echo(    $adapters = @(Get-NetAdapter -Physical -ErrorAction Stop ^| Where-Object { [string]$_.Status -eq 'Up' }^)
echo(    if ($adapters.Count -eq 0^) {
echo(        Add-Result -Id 'nic-power' -Description $description -Status Skipped -Detail 'no connected physical network adapters'
echo(        return
echo(    }
echo(    foreach ($adapter in $adapters^) {
echo(        $name = [string]$adapter.Name
echo(        $id = 'nic-power:' + $name
echo(        $label = '{0} ({1}^)' -f $description, $name
echo(        try {
echo(            $power = Get-NetAdapterPowerManagement -Name $name -ErrorAction SilentlyContinue
echo(            if ($null -eq $power^) {
echo(                Add-Result -Id $id -Description $label -Status Skipped -Detail 'adapter does not expose power management'
echo(                continue
echo(            }
echo(            $state = [string]$power.AllowComputerToTurnOffDevice
echo(            if ($state -ne 'Enabled'^) {
echo(                Add-Result -Id $id -Description $label -Status Skipped -Detail ('setting is {0}' -f $state^)
echo(                continue
echo(            }
echo(            if ($script:Opt['DryRun']^) {
echo(                Add-Result -Id $id -Description $label -Status DryRun -Detail 'would disable AllowComputerToTurnOffDevice'
echo(                continue
echo(            }
echo(            Add-Baseline -Entry @{ Key = ('Nic^|{0}' -f $name^); Type = 'Nic'; Name = $name; Value = $state }
echo(            Write-Log -Level INFO -Message ('Changing this setting restarts adapter {0}; the connection drops for a few seconds.' -f $name^)
echo(            $power.AllowComputerToTurnOffDevice = 'Disabled'
echo(            $power ^| Set-NetAdapterPowerManagement -ErrorAction Stop
echo(            $after = [string](Get-NetAdapterPowerManagement -Name $name -ErrorAction Stop^).AllowComputerToTurnOffDevice
echo(            if ($after -ne 'Disabled'^) { throw ('the driver still reports {0}' -f $after^) }
echo(            Add-Result -Id $id -Description $label -Status Applied
echo(        }
echo(        catch {
echo(            Add-Result -Id $id -Description $label -Status Failed -Detail $_.Exception.Message
echo(        }
echo(    }
echo(}
echo(
echo(function Invoke-StepPagingExecutive {
echo(    [CmdletBinding(^)]
echo(    param(^)
echo(    $description = 'Keep kernel code in RAM (DisablePagingExecutive^)'
echo(    if ($script:RamGb -lt 16^) {
echo(        Add-Result -Id 'paging-executive' -Description $description -Status Skipped -Detail ('needs 16 GB RAM or more; found {0} GB' -f $script:RamGb^)
echo(        return
echo(    }
echo(    Set-TweakRegistry -Id 'paging-executive' -Description $description -Hive LocalMachine `
echo(        -SubKey 'SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management' -Name 'DisablePagingExecutive' -Kind DWord -Value 1
echo(    $script:NeedsRestart = $true
echo(}
echo(
echo(function Invoke-StepMenuDelay {
echo(    [CmdletBinding(^)]
echo(    param(^)
echo(    $sid = Get-TargetUserSid
echo(    Write-Log -Level INFO -Message ('Per-user setting is applied to the profile of {0}.' -f $sid^)
echo(    Set-TweakRegistry -Id 'menu-show-delay' -Description 'Menu show delay 0 ms (MenuShowDelay^)' -Hive Users `
echo(        -SubKey ('{0}\Control Panel\Desktop' -f $sid^) -Name 'MenuShowDelay' -Kind String -Value '0'
echo(    $script:NeedsSignOut = $true
echo(}
echo(
echo(function Invoke-StepUsbSuspend {
echo(    [CmdletBinding(^)]
echo(    param(^)
echo(    $modes = @('AC'^)
echo(    if ($script:IsPortable^) {
echo(        Write-Log -Level INFO -Message 'Portable computer: USB selective suspend stays enabled on battery.'
echo(    }
echo(    else {
echo(        $modes += 'DC'
echo(    }
echo(    Set-TweakPower -Id 'usb-selective-suspend' -Description 'USB selective suspend off' -SubGroup $script:GuidSubUsb `
echo(        -Setting $script:GuidUsbSelectiveSuspend -Modes $modes -Value 0
echo(}
echo(
echo(function Invoke-StepMouse {
echo(    [CmdletBinding(^)]
echo(    param(^)
echo(    $sid = Get-TargetUserSid
echo(    $key = '{0}\Control Panel\Mouse' -f $sid
echo(    Set-TweakRegistry -Id 'mouse-speed' -Description 'Pointer acceleration off (MouseSpeed^)' -Hive Users -SubKey $key -Name 'MouseSpeed' -Kind String -Value '0'
echo(    Set-TweakRegistry -Id 'mouse-threshold1' -Description 'Pointer acceleration off (MouseThreshold1^)' -Hive Users -SubKey $key -Name 'MouseThreshold1' -Kind String -Value '0'
echo(    Set-TweakRegistry -Id 'mouse-threshold2' -Description 'Pointer acceleration off (MouseThreshold2^)' -Hive Users -SubKey $key -Name 'MouseThreshold2' -Kind String -Value '0'
echo(    $script:NeedsSignOut = $true
echo(}
echo(
echo(function Invoke-StepCpuMinState {
echo(    [CmdletBinding(^)]
echo(    param(^)
echo(    Set-TweakPower -Id 'cpu-min-state' -Description 'Minimum processor state 100 percent' -SubGroup $script:GuidSubProcessor `
echo(        -Setting $script:GuidProcThrottleMin -Modes @('AC'^) -Value 100
echo(}
echo(
echo(function Invoke-StepSysMain {
echo(    [CmdletBinding(^)]
echo(    param(^)
echo(    $id = 'sysmain'
echo(    $description = 'Disable SysMain (Superfetch^)'
echo(    $media = Get-SystemDriveMediaType
echo(    if ($media -ne 'SSD'^) {
echo(        Add-Result -Id $id -Description $description -Status Skipped -Detail ('system drive media type is {0}, not a confirmed SSD' -f $media^)
echo(        return
echo(    }
echo(    if ($script:RamGb -lt 8^) {
echo(        Add-Result -Id $id -Description $description -Status Skipped -Detail ('needs 8 GB RAM or more; found {0} GB' -f $script:RamGb^)
echo(        return
echo(    }
echo(    $service = Get-CimInstance -ClassName Win32_Service -Filter ^"Name='SysMain'^" -ErrorAction Stop
echo(    if ($null -eq $service^) {
echo(        Add-Result -Id $id -Description $description -Status Skipped -Detail 'service not present'
echo(        return
echo(    }
echo(    if ($service.StartMode -eq 'Disabled'^) {
echo(        Add-Result -Id $id -Description $description -Status Skipped -Detail 'already disabled'
echo(        return
echo(    }
echo(    if ($script:Opt['DryRun']^) {
echo(        Add-Result -Id $id -Description $description -Status DryRun -Detail ('would disable the service (start mode is {0}^)' -f $service.StartMode^)
echo(        return
echo(    }
echo(    $delayed = $false
echo(    if (@($service.PSObject.Properties.Name^) -contains 'DelayedAutoStart'^) { $delayed = [bool]$service.DelayedAutoStart }
echo(    Add-Baseline -Entry @{
echo(        Key = 'Service^|SysMain'; Type = 'Service'; Name = 'SysMain'; StartMode = [string]$service.StartMode
echo(        Delayed = $delayed; WasRunning = ([string]$service.State -eq 'Running'^)
echo(    }
echo(    Set-ServiceStartMode -Name 'SysMain' -Mode 'disabled'
echo(    if ([string]$service.State -eq 'Running'^) {
echo(        try {
echo(            Stop-Service -Name 'SysMain' -Force -ErrorAction Stop
echo(        }
echo(        catch {
echo(            Write-Log -Level WARN -Message ('SysMain is disabled but could not be stopped now; it stops at the next restart: {0}' -f $_.Exception.Message^)
echo(        }
echo(    }
echo(    $after = Get-CimInstance -ClassName Win32_Service -Filter ^"Name='SysMain'^" -ErrorAction Stop
echo(    if ($after.StartMode -ne 'Disabled'^) { throw ('start mode is still {0} after the change' -f $after.StartMode^) }
echo(    Add-Result -Id $id -Description $description -Status Applied
echo(}
echo(
echo(function Invoke-StepTdr {
echo(    [CmdletBinding(^)]
echo(    param(^)
echo(    $key = 'SYSTEM\CurrentControlSet\Control\GraphicsDrivers'
echo(    Write-Log -Level WARN -Message 'Microsoft documents the TDR keys as driver-development settings and advises end users not to change them.'
echo(    Set-TweakRegistry -Id 'tdr-delay' -Description 'GPU timeout 10 s (TdrDelay, default 2^)' -Hive LocalMachine -SubKey $key -Name 'TdrDelay' -Kind DWord -Value 10
echo(    Set-TweakRegistry -Id 'tdr-ddi-delay' -Description 'GPU driver wait 10 s (TdrDdiDelay, default 5^)' -Hive LocalMachine -SubKey $key -Name 'TdrDdiDelay' -Kind DWord -Value 10
echo(    $script:NeedsRestart = $true
echo(}
echo(
echo(# ----------------------------------------------------------------------------
echo(# Undo
echo(# ----------------------------------------------------------------------------
echo(function Restore-RegistryEntry {
echo(    [CmdletBinding(^)]
echo(    param([Parameter(Mandatory^)]$Entry^)
echo(    if (-not [bool]$Entry.Existed^) {
echo(        Remove-RegistryValueRaw -Hive ([string]$Entry.Hive^) -SubKey ([string]$Entry.SubKey^) -Name ([string]$Entry.Name^)
echo(        return
echo(    }
echo(    $kind = [Enum]::Parse([Microsoft.Win32.RegistryValueKind], [string]$Entry.Kind^)
echo(    $value = if ($kind -eq [Microsoft.Win32.RegistryValueKind]::DWord^) { [int]$Entry.Value } else { [string]$Entry.Value }
echo(    Set-RegistryValueRaw -Hive ([string]$Entry.Hive^) -SubKey ([string]$Entry.SubKey^) -Name ([string]$Entry.Name^) -Kind $kind -Value $value
echo(}
echo(
echo(function Restore-PowerEntry {
echo(    [CmdletBinding(^)]
echo(    param([Parameter(Mandatory^)]$Entry^)
echo(    Set-PowerValue -Scheme ([string]$Entry.Scheme^) -SubGroup ([string]$Entry.SubGroup^) -Setting ([string]$Entry.Setting^) `
echo(        -Mode ([string]$Entry.Mode^) -Value ([int]$Entry.Value^)
echo(    $script:PowerSchemesToApply[[string]$Entry.Scheme] = $true
echo(}
echo(
echo(function Restore-ServiceEntry {
echo(    [CmdletBinding(^)]
echo(    param([Parameter(Mandatory^)]$Entry^)
echo(    $mode = switch ([string]$Entry.StartMode^) {
echo(        'Auto' { if ([bool]$Entry.Delayed^) { 'delayed-auto' } else { 'auto' } }
echo(        'Manual' { 'demand' }
echo(        'Disabled' { 'disabled' }
echo(        default { throw ('Unsupported recorded start mode {0}.' -f $Entry.StartMode^) }
echo(    }
echo(    Set-ServiceStartMode -Name ([string]$Entry.Name^) -Mode $mode
echo(    if ([bool]$Entry.WasRunning -and $mode -ne 'disabled'^) {
echo(        try {
echo(            Start-Service -Name ([string]$Entry.Name^) -ErrorAction Stop
echo(        }
echo(        catch {
echo(            Write-Log -Level WARN -Message ('{0} was restored but could not be started now: {1}' -f $Entry.Name, $_.Exception.Message^)
echo(        }
echo(    }
echo(}
echo(
echo(function Restore-NicEntry {
echo(    [CmdletBinding(^)]
echo(    param([Parameter(Mandatory^)]$Entry^)
echo(    $power = Get-NetAdapterPowerManagement -Name ([string]$Entry.Name^) -ErrorAction Stop
echo(    $power.AllowComputerToTurnOffDevice = [string]$Entry.Value
echo(    $power ^| Set-NetAdapterPowerManagement -ErrorAction Stop
echo(}
echo(
echo(function Invoke-Undo {
echo(    [CmdletBinding(^)]
echo(    param(^)
echo(    $entries = @($script:Baseline^)
echo(    if ($entries.Count -eq 0^) {
echo(        Write-Log -Level WARN -Message ('Nothing to undo: no recorded values were found in {0}.' -f $script:BaselineFile^)
echo(        return
echo(    }
echo(    Write-Log -Level INFO -Message ('Restoring {0} recorded value(s^).' -f $entries.Count^)
echo(    foreach ($entry in $entries^) {
echo(        $id = [string]$entry.Key
echo(        try {
echo(            if ($script:Opt['DryRun']^) {
echo(                Add-Result -Id $id -Description ('Restore {0}' -f $entry.Type^) -Status DryRun -Detail 'would restore the recorded value'
echo(                continue
echo(            }
echo(            switch ([string]$entry.Type^) {
echo(                'Registry' { Restore-RegistryEntry -Entry $entry }
echo(                'Power' { Restore-PowerEntry -Entry $entry }
echo(                'Service' { Restore-ServiceEntry -Entry $entry }
echo(                'Nic' { Restore-NicEntry -Entry $entry }
echo(                default { throw ('Unknown baseline entry type {0}.' -f $entry.Type^) }
echo(            }
echo(            Add-Result -Id $id -Description ('Restore {0}' -f $entry.Type^) -Status Restored
echo(        }
echo(        catch {
echo(            Add-Result -Id $id -Description ('Restore {0}' -f $entry.Type^) -Status Failed -Detail $_.Exception.Message
echo(        }
echo(    }
echo(    if (-not $script:Opt['DryRun']^) {
echo(        Invoke-PowerApply
echo(        $failed = @($script:Results ^| Where-Object { $_.Status -eq 'Failed' }^)
echo(        if ($failed.Count -eq 0^) {
echo(            $archive = Join-Path -Path $script:AppDir -ChildPath ('baseline_restored_{0}.json' -f (Get-Date -Format 'yyyyMMdd_HHmmss'^)^)
echo(            Move-Item -LiteralPath $script:BaselineFile -Destination $archive -Force
echo(            Write-Log -Level INFO -Message ('Baseline archived as {0}.' -f $archive^)
echo(        }
echo(        else {
echo(            Write-Log -Level WARN -Message 'Some values could not be restored; the baseline file was kept so /undo can be run again.'
echo(        }
echo(    }
echo(    $script:NeedsRestart = $true
echo(}
echo(
echo(# ----------------------------------------------------------------------------
echo(# Main flow
echo(# ----------------------------------------------------------------------------
echo(function Enter-SingleInstance {
echo(    [CmdletBinding(^)]
echo(    param(^)
echo(    $script:Mutex = New-Object -TypeName System.Threading.Mutex -ArgumentList @($false, 'Global\WindowsPerformanceTweaks'^)
echo(    try {
echo(        $script:MutexHeld = $script:Mutex.WaitOne(0^)
echo(    }
echo(    catch [System.Threading.AbandonedMutexException] {
echo(        $script:MutexHeld = $true
echo(    }
echo(    return $script:MutexHeld
echo(}
echo(
echo(function Wait-ForKey {
echo(    [CmdletBinding(^)]
echo(    param(^)
echo(    if ($script:SkipPause^) { return }
echo(    if ($null -ne $script:Opt -and $script:Opt['NoPause']^) { return }
echo(    try {
echo(        if ([Console]::IsInputRedirected^) { return }
echo(        Write-Host 'Press any key to close this window...'
echo(        [void][Console]::ReadKey($true^)
echo(    }
echo(    catch {
echo(        Write-Log -Level INFO -Message ('Not waiting for a key press: {0}' -f $_.Exception.Message^)
echo(    }
echo(}
echo(
echo(function Show-Summary {
echo(    [CmdletBinding(^)]
echo(    param(^)
echo(    $applied = @($script:Results ^| Where-Object { $_.Status -eq 'Applied' -or $_.Status -eq 'Restored' }^).Count
echo(    $skipped = @($script:Results ^| Where-Object { $_.Status -eq 'Skipped' }^).Count
echo(    $failed = @($script:Results ^| Where-Object { $_.Status -eq 'Failed' }^).Count
echo(    $dry = @($script:Results ^| Where-Object { $_.Status -eq 'DryRun' }^).Count
echo(    Write-Log -Level INFO -Message ('Summary: {0} applied, {1} skipped, {2} failed, {3} dry-run.' -f $applied, $skipped, $failed, $dry^)
echo(    foreach ($item in @($script:Results ^| Where-Object { $_.Status -eq 'Failed' }^)^) {
echo(        Write-Log -Level ERROR -Message ('Failed: {0} - {1}' -f $item.Description, $item.Detail^)
echo(    }
echo(    if ($failed -gt 0^) {
echo(        Write-Log -Level WARN -Message 'Finished with errors. Review the messages above or the log file.'
echo(    }
echo(    elseif ($dry -gt 0^) {
echo(        Write-Log -Level INFO -Message 'Dry run complete. Nothing was changed.'
echo(    }
echo(    else {
echo(        Write-Log -Level OK -Message 'Finished without errors.'
echo(    }
echo(    if ($script:NeedsRestart -and $dry -eq 0^) {
echo(        Write-Log -Level INFO -Message 'Restart Windows for all changes to take effect.'
echo(    }
echo(    if ($script:NeedsSignOut -and -not $script:NeedsRestart -and $dry -eq 0^) {
echo(        Write-Log -Level INFO -Message 'Sign out and back in for the per-user changes to take effect.'
echo(    }
echo(    if ($null -ne $script:LogFile^) {
echo(        Write-Log -Level INFO -Message ('Log file: {0}' -f $script:LogFile^)
echo(    }
echo(    Write-Log -Level INFO -Message 'To revert the changes made by this script, run it again with /undo.'
echo(}
echo(
echo(function Invoke-Main {
echo(    [CmdletBinding(^)]
echo(    param(^)
echo(    $script:Opt = ConvertFrom-ArgumentString -Text $env:OPTWIN_ARGS
echo(    $opt = $script:Opt
echo(
echo(    if ($opt['Help'] -or $opt['Unknown'].Count -gt 0^) {
echo(        if ($opt['Unknown'].Count -gt 0^) {
echo(            Write-Host ('Unknown option(s^): {0}' -f ($opt['Unknown'] -join ' '^)^) -ForegroundColor Red
echo(        }
echo(        Show-Usage
echo(        $script:ExitCode = if ($opt['Unknown'].Count -gt 0^) { 2 } else { 0 }
echo(        return
echo(    }
echo(
echo(    if ($ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage'^) {
echo(        Write-Log -Level ERROR -Message ('PowerShell is running in {0} mode (for example under an application control policy^); this script needs FullLanguage.' -f $ExecutionContext.SessionState.LanguageMode^)
echo(        $script:ExitCode = 3
echo(        return
echo(    }
echo(    if ($PSVersionTable.PSVersion.Major -lt 5^) {
echo(        Write-Log -Level ERROR -Message 'Windows PowerShell 5.1 or later is required.'
echo(        $script:ExitCode = 3
echo(        return
echo(    }
echo(
echo(    $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
echo(    $script:OsBuild = [int]$os.BuildNumber
echo(    if ([int]$os.ProductType -ne 1 -or $script:OsBuild -lt 10240^) {
echo(        Write-Log -Level ERROR -Message ('Only Windows 10 and Windows 11 client editions are supported (found {0}, build {1}^).' -f $os.Caption, $script:OsBuild^)
echo(        $script:ExitCode = 3
echo(        return
echo(    }
echo(
echo(    if (-not (Test-Elevated^)^) {
echo(        if ($opt['NoElevate']^) {
echo(            Write-Log -Level ERROR -Message 'Administrator rights are required. Run this script as administrator.'
echo(            $script:ExitCode = 4
echo(            return
echo(        }
echo(        Write-Log -Level INFO -Message 'Administrator rights are required. Requesting elevation (UAC prompt^)...'
echo(        try {
echo(            $startArgs = @{ FilePath = $env:OPTWIN_SELF; Verb = 'RunAs' }
echo(            if (-not [string]::IsNullOrWhiteSpace($env:OPTWIN_ARGS^)^) { $startArgs['ArgumentList'] = $env:OPTWIN_ARGS }
echo(            Start-Process @startArgs
echo(            $script:SkipPause = $true
echo(            $script:ExitCode = 0
echo(        }
echo(        catch {
echo(            Write-Log -Level ERROR -Message ('Elevation failed or was cancelled: {0}' -f $_.Exception.Message^)
echo(            $script:ExitCode = 4
echo(        }
echo(        return
echo(    }
echo(
echo(    if (-not (Enter-SingleInstance^)^) {
echo(        Write-Log -Level ERROR -Message 'Another instance of this script is already running.'
echo(        $script:ExitCode = 3
echo(        return
echo(    }
echo(
echo(    try {
echo(        New-Item -ItemType Directory -Path (Join-Path -Path $script:AppDir -ChildPath 'logs'^) -Force ^| Out-Null
echo(        Set-AdminOnlyDirectory -Path $script:AppDir
echo(    }
echo(    catch {
echo(        Write-Log -Level ERROR -Message ('Cannot create {0}: {1}' -f $script:AppDir, $_.Exception.Message^)
echo(        $script:ExitCode = 3
echo(        return
echo(    }
echo(    $script:LogFile = Join-Path -Path (Join-Path -Path $script:AppDir -ChildPath 'logs'^) -ChildPath ('optimize_{0}.log' -f (Get-Date -Format 'yyyyMMdd_HHmmss'^)^)
echo(
echo(    $computer = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
echo(    $bytesPerGiB = 1073741824
echo(    $script:RamGb = [math]::Round(([double]$computer.TotalPhysicalMemory^) / $bytesPerGiB, 1^)
echo(    $script:IsPortable = Test-PortableComputer
echo(
echo(    Write-Log -Level INFO -Message ('Windows performance tweaks {0}' -f $script:Version^)
echo(    Write-Log -Level INFO -Message ('{0}, build {1}, PowerShell {2}, 64-bit process: {3}' -f $os.Caption, $script:OsBuild, $PSVersionTable.PSVersion, [Environment]::Is64BitProcess^)
echo(    Write-Log -Level INFO -Message ('User {0}, RAM {1} GB, portable computer: {2}' -f [Security.Principal.WindowsIdentity]::GetCurrent(^).Name, $script:RamGb, $script:IsPortable^)
echo(    Write-Log -Level INFO -Message ('Options: {0}' -f (($opt.Keys ^| Where-Object { $opt[$_] -is [bool] -and $opt[$_] } ^| Sort-Object^) -join ', '^)^)
echo(
echo(    Import-Baseline
echo(
echo(    if ($opt['Undo']^) {
echo(        Invoke-Undo
echo(        Show-Summary
echo(        $script:ExitCode = if (@($script:Results ^| Where-Object { $_.Status -eq 'Failed' }^).Count -gt 0^) { 1 } else { 0 }
echo(        return
echo(    }
echo(
echo(    if ($opt['DryRun']^) {
echo(        Write-Log -Level DRY -Message 'Dry run: nothing will be changed.'
echo(    }
echo(    elseif ($opt['NoRestorePoint']^) {
echo(        Write-Log -Level WARN -Message 'Skipping the restore point (/norestorepoint^). The built-in /undo still works.'
echo(    }
echo(    else {
echo(        Write-Log -Level INFO -Message 'Creating a system restore point...'
echo(        try {
echo(            $sequence = New-TweakRestorePoint
echo(            Write-Log -Level OK -Message ('Restore point created (sequence number {0}^).' -f $sequence^)
echo(        }
echo(        catch {
echo(            Write-Log -Level ERROR -Message ('Could not create a restore point: {0}' -f $_.Exception.Message^)
echo(            Write-Log -Level ERROR -Message 'No changes were made. Turn on System Protection for the system drive, or run again with /norestorepoint.'
echo(            $script:ExitCode = 5
echo(            return
echo(        }
echo(    }
echo(
echo(    $steps = New-Object -TypeName 'System.Collections.Generic.List[object]'
echo(    $steps.Add(@{ Name = 'Hardware-accelerated GPU scheduling'; Run = { Invoke-StepGpuScheduling } }^)
echo(    $steps.Add(@{ Name = 'Multimedia scheduler (network throttling, responsiveness, games task^)'; Run = { Invoke-StepMmcss } }^)
echo(    $steps.Add(@{ Name = 'Network adapter power saving'; Run = { Invoke-StepNicPower } }^)
echo(    $steps.Add(@{ Name = 'Keep kernel code in RAM'; Run = { Invoke-StepPagingExecutive } }^)
echo(    $steps.Add(@{ Name = 'Menu show delay'; Run = { Invoke-StepMenuDelay } }^)
echo(    $steps.Add(@{ Name = 'USB selective suspend'; Run = { Invoke-StepUsbSuspend } }^)
echo(    if ($opt['Mouse']^) { $steps.Add(@{ Name = 'Pointer acceleration'; Run = { Invoke-StepMouse } }^) }
echo(    if ($opt['Cpu']^) { $steps.Add(@{ Name = 'Minimum processor state'; Run = { Invoke-StepCpuMinState } }^) }
echo(    if ($opt['SysMain']^) { $steps.Add(@{ Name = 'SysMain (Superfetch^)'; Run = { Invoke-StepSysMain } }^) }
echo(    if ($opt['Tdr']^) { $steps.Add(@{ Name = 'GPU timeout (TDR^)'; Run = { Invoke-StepTdr } }^) }
echo(
echo(    $notSelected = @(^)
echo(    if (-not $opt['Mouse']^) { $notSelected += '/mouse' }
echo(    if (-not $opt['Cpu']^) { $notSelected += '/cpu' }
echo(    if (-not $opt['SysMain']^) { $notSelected += '/sysmain' }
echo(    if (-not $opt['Tdr']^) { $notSelected += '/tdr' }
echo(    if ($notSelected.Count -gt 0^) {
echo(        Write-Log -Level INFO -Message ('Optional tweaks not selected: {0} (or /all^).' -f ($notSelected -join ' '^)^)
echo(    }
echo(
echo(    $index = 0
echo(    foreach ($step in $steps^) {
echo(        $index++
echo(        Write-Log -Level INFO -Message ('[{0}/{1}] {2}' -f $index, $steps.Count, $step['Name']^)
echo(        try {
echo(            ^& $step['Run']
echo(        }
echo(        catch {
echo(            Add-Result -Id ([string]$step['Name']^) -Description ([string]$step['Name']^) -Status Failed -Detail $_.Exception.Message
echo(        }
echo(    }
echo(
echo(    try {
echo(        Invoke-PowerApply
echo(    }
echo(    catch {
echo(        Add-Result -Id 'power-apply' -Description 'Re-activate the power scheme' -Status Failed -Detail $_.Exception.Message
echo(    }
echo(
echo(    Show-Summary
echo(    $script:ExitCode = if (@($script:Results ^| Where-Object { $_.Status -eq 'Failed' }^).Count -gt 0^) { 1 } else { 0 }
echo(}
echo(
echo(# OPTWIN_NORUN lets the test suite load the functions above without running them.
echo(if ([string]::IsNullOrEmpty($env:OPTWIN_NORUN^)^) {
echo(    try {
echo(        Invoke-Main
echo(    }
echo(    catch {
echo(        $script:ExitCode = 1
echo(        Write-Log -Level ERROR -Message ('Unexpected error: {0}' -f $_.Exception.Message^)
echo(        Write-Log -Level ERROR -Message ('At: {0}' -f $_.ScriptStackTrace^)
echo(    }
echo(    finally {
echo(        if ($script:MutexHeld -and $null -ne $script:Mutex^) { $script:Mutex.ReleaseMutex(^) }
echo(    }
echo(    Wait-ForKey
echo(    exit $script:ExitCode
echo(}
) > "%WR_PS1%"
if not exist "%WR_PS1%" (
    echo ERROR: Could not write the helper script.
    endlocal
    exit /b 1
)
endlocal
exit /b 0

