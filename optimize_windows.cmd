@echo off
rem Purpose: Apply or undo selected Windows performance settings.
setlocal EnableExtensions DisableDelayedExpansion
set "ERRORLEVEL="
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" || exit /b 1
set "WR_SELF=%~f0"
set "OPTWIN_SELF=%~f0"
set "OPTWIN_ARGS="
set "OPTWIN_HELP=/?"
set "OPTWIN_DASH_HELP=-?"

:options
if "%~1"=="" goto :end_options
if "%~1"=="%OPTWIN_HELP%" goto :help_option
if "%~1"=="%OPTWIN_DASH_HELP%" goto :help_option
for %%O in (undo dryrun norestorepoint nopause noelevate mouse cpu sysmain tdr all help h) do for %%P in (/ -) do if /i "%~1"=="%%P%%O" (
    rem Only one allowlisted option is appended per pass.
    rem LINT:IGNORE P016
    set "OPTWIN_ARGS=%OPTWIN_ARGS% /%%O"
    goto :next_option
)
echo Unknown option. Use /help.
exit /b 2

:help_option
set "OPTWIN_ARGS=%OPTWIN_ARGS% /help"
goto :next_option

:end_options
rem A quoted empty token is not the end of the argument list.
if not "%1"=="" exit /b 2
if defined WINDOWSRESCUE_EXTRACT goto :extract
goto :run

:next_option
shift /1
rem Each pass consumes an argument and empty input exits the loop.
goto :options

:run
call :resolve_powershell
if errorlevel 1 exit /b 1
call :stage_payload
if errorlevel 1 exit /b 1
call :extract_payload
if errorlevel 1 goto :failed_write
"%PSEXE%" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "%WR_PS1%" %OPTWIN_ARGS%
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
Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
$script:CommandOptions = $args -join ' '
$script:Launcher = $env:WR_SELF
if (-not $script:Launcher) { $script:Launcher = $env:OPTWIN_SELF }
if (-not $script:Launcher) { $script:Launcher = $PSCommandPath }

# ----------------------------------------------------------------------------
# Constants and script state
# ----------------------------------------------------------------------------
$script:Version = '2.0.0'
$script:AppDir = Join-Path -Path ([Environment]::GetFolderPath('CommonApplicationData')) -ChildPath 'WindowsPerformanceTweaks'
$script:BaselineFile = Join-Path -Path $script:AppDir -ChildPath 'baseline.json'
$script:RestorePointName = 'Before Windows performance tweaks'
$script:PowerCfg = Join-Path -Path $env:SystemRoot -ChildPath 'System32\powercfg.exe'

$script:GuidSubUsb = '2a737441-1930-4402-8d77-b2bebba308a3'
$script:GuidUsbSelectiveSuspend = '48e6b7a6-50f5-4782-a5d4-53bb8f07e226'
$script:GuidSubProcessor = '54533251-82be-4824-96c1-47b60b740d00'
$script:GuidProcThrottleMin = '893dee8e-2bef-41e0-89c6-b55d0929964c'

$script:LogFile = $null
$script:Results = New-Object -TypeName 'System.Collections.Generic.List[object]'
$script:Baseline = New-Object -TypeName 'System.Collections.Generic.List[object]'
$script:PowerSchemesToApply = @{}
$script:NeedsRestart = $false
$script:NeedsSignOut = $false
$script:SkipPause = $false
$script:OsBuild = 0
$script:RenameEventId = 0x177B
$script:Windows10Version2004 = 0x7D4
$script:Windows10Build2004 = 0x4A61
$script:Windows10MinBuild = 0x2800
$script:NetworkThrottlingOff = [uint32]::MaxValue
$script:RamGb = 0.0
$script:IsPortable = $false
$script:Mutex = $null
$script:MutexHeld = $false
$script:SecureState = $false
$script:ExitCode = 1
$script:Opt = $null

# ----------------------------------------------------------------------------
# Logging and result tracking
# ----------------------------------------------------------------------------
function Write-Log {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateSet('INFO', 'OK', 'SKIP', 'WARN', 'ERROR', 'DRY')][string]$Level,
        [Parameter(Mandatory)][string]$Message
    )
    $stamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    $color = switch ($Level) {
        'OK' { 'Green' }
        'WARN' { 'Yellow' }
        'ERROR' { 'Red' }
        'DRY' { 'Cyan' }
        'SKIP' { 'DarkGray' }
        default { 'Gray' }
    }
    Write-Host ('[{0,-5}] {1}' -f $Level, $Message) -ForegroundColor $color
    if ($null -ne $script:LogFile) {
        try {
            Add-Content -LiteralPath $script:LogFile -Value ('{0} [{1,-5}] {2}' -f $stamp, $Level, $Message) -Encoding UTF8
        }
        catch {
            $script:LogFile = $null
            Write-Host ('[WARN ] Writing to the log file failed and file logging was turned off: {0}' -f $_.Exception.Message) -ForegroundColor Yellow
        }
    }
}

function Add-Result {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Id,
        [Parameter(Mandatory)][string]$Description,
        [Parameter(Mandatory)][ValidateSet('Applied', 'Skipped', 'Failed', 'DryRun', 'Restored')][string]$Status,
        [string]$Detail = ''
    )
    $script:Results.Add([pscustomobject]@{ Id = $Id; Description = $Description; Status = $Status; Detail = $Detail })
    $level = switch ($Status) {
        'Applied' { 'OK' }
        'Restored' { 'OK' }
        'Skipped' { 'SKIP' }
        'DryRun' { 'DRY' }
        default { 'ERROR' }
    }
    $text = if ($Detail) { '{0} - {1}' -f $Description, $Detail } else { $Description }
    Write-Log -Level $level -Message ('{0}: {1}' -f $Status.ToUpperInvariant(), $text)
}

# ----------------------------------------------------------------------------
# Option parsing
# ----------------------------------------------------------------------------
function ConvertFrom-ArgumentString {
    [CmdletBinding()]
    param([AllowEmptyString()][AllowNull()][string]$Text)
    $opt = @{
        Undo = $false; DryRun = $false; NoRestorePoint = $false; NoPause = $false; NoElevate = $false
        Help = $false; Mouse = $false; Tdr = $false; SysMain = $false; Cpu = $false; Unknown = @()
    }
    if ([string]::IsNullOrWhiteSpace($Text)) { return $opt }
    foreach ($token in ($Text -split '\s+')) {
        if ([string]::IsNullOrEmpty($token)) { continue }
        switch ($token.TrimStart([char[]]'/-').ToLowerInvariant()) {
            'undo' { $opt['Undo'] = $true }
            'dryrun' { $opt['DryRun'] = $true }
            'norestorepoint' { $opt['NoRestorePoint'] = $true }
            'nopause' { $opt['NoPause'] = $true }
            'noelevate' { $opt['NoElevate'] = $true }
            'mouse' { $opt['Mouse'] = $true }
            'cpu' { $opt['Cpu'] = $true }
            'sysmain' { $opt['SysMain'] = $true }
            'tdr' { $opt['Tdr'] = $true }
            'all' { $opt['Mouse'] = $true; $opt['Cpu'] = $true; $opt['SysMain'] = $true; $opt['Tdr'] = $true }
            { $_ -in @('help', 'h', '?') } { $opt['Help'] = $true }
            default { $opt['Unknown'] += $token }
        }
    }
    return $opt
}

function Show-Usage {
    [CmdletBinding()]
    param()
    Write-Host ('Windows performance tweaks {0}' -f $script:Version)
    Write-Host ''
    Write-Host 'Usage: optimize_windows.cmd [options]'
    Write-Host '  (no options)      Apply the recommended tweaks.'
    Write-Host '  /undo             Restore every value recorded by earlier runs.'
    Write-Host '  /dryrun           Show what would change; write nothing.'
    Write-Host '  /norestorepoint   Skip the system restore point (built-in /undo still works).'
    Write-Host '  /nopause          Do not wait for a key press at the end.'
    Write-Host '  /noelevate        Fail instead of asking for administrator rights.'
    Write-Host '  /mouse            Also disable pointer acceleration.'
    Write-Host '  /cpu              Also set the minimum processor state to 100 percent on AC.'
    Write-Host '  /sysmain          Also disable SysMain (Superfetch) on SSD systems.'
    Write-Host '  /tdr              Also raise the GPU timeout (TDR) delays.'
    Write-Host '  /all              Same as /mouse /cpu /sysmain /tdr.'
    Write-Host '  /help             Show this help.'
}

# ----------------------------------------------------------------------------
# Environment helpers
# ----------------------------------------------------------------------------

function Set-AdminOnlyDirectory {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    $acl = New-Object System.Security.AccessControl.DirectorySecurity
    $acl.SetAccessRuleProtection($true, $false)
    $inherit = [System.Security.AccessControl.InheritanceFlags]'ContainerInherit,ObjectInherit'
    $none = [System.Security.AccessControl.PropagationFlags]::None
    $allow = [System.Security.AccessControl.AccessControlType]::Allow
    $rights = [System.Security.AccessControl.FileSystemRights]::FullControl
    foreach ($sid in @('S-1-5-18', 'S-1-5-32-544')) {
        $id = New-Object System.Security.Principal.SecurityIdentifier $sid
        $rule = New-Object System.Security.AccessControl.FileSystemAccessRule($id, $rights, $inherit, $none, $allow)
        $acl.AddAccessRule($rule)
    }
    $acl.SetOwner([Security.Principal.SecurityIdentifier]'S-1-5-32-544')
    # Prior releases left the creating administrator as owner and CreateDirectory
    # does not revise an existing directory. Prove the path is not redirected and
    # has no unexpected Allow grants before resealing, then trust the sealed ACL.
    if (Test-Path -LiteralPath $Path) {
        Assert-ResealableStatePath -Path $Path
        Set-Acl -LiteralPath $Path -AclObject $acl
    } else {
        [void][IO.Directory]::CreateDirectory($Path, $acl)
    }
    Assert-PrivateStatePath -Path $Path
}

function Repair-PrivateStateFile {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    $acl = New-Object System.Security.AccessControl.FileSecurity
    $acl.SetAccessRuleProtection($true, $false)
    $allow = [System.Security.AccessControl.AccessControlType]::Allow
    $rights = [System.Security.AccessControl.FileSystemRights]::FullControl
    foreach ($sid in @('S-1-5-18', 'S-1-5-32-544')) {
        $id = New-Object System.Security.Principal.SecurityIdentifier $sid
        $rule = New-Object System.Security.AccessControl.FileSystemAccessRule($id, $rights, $allow)
        $acl.AddAccessRule($rule)
    }
    $acl.SetOwner([Security.Principal.SecurityIdentifier]'S-1-5-32-544')
    Assert-ResealableStatePath -Path $Path
    Set-Acl -LiteralPath $Path -AclObject $acl
    Assert-PrivateStatePath -Path $Path
}

function Assert-ResealableStatePath {
    param([string]$Path)
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Refusing redirected state path: $Path" }
    # Allow SYSTEM, Administrators, and the elevating administrator (prior-release owner).
    $trusted = @('S-1-5-18', 'S-1-5-32-544', [Security.Principal.WindowsIdentity]::GetCurrent().User.Value)
    $acl = Get-Acl -LiteralPath $Path
    foreach ($rule in $acl.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier])) {
        if ($rule.AccessControlType -eq 'Allow' -and $trusted -notcontains $rule.IdentityReference.Value) {
            throw "Unexpected access grant on $Path; existing data was not used or overwritten."
        }
    }
}

function Assert-PrivateStatePath {
    param([string]$Path)
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Refusing redirected state path: $Path" }
    $acl = Get-Acl -LiteralPath $Path
    $trusted = @('S-1-5-18', 'S-1-5-32-544')
    if ($trusted -notcontains $acl.GetOwner([Security.Principal.SecurityIdentifier]).Value) {
        throw "Untrusted owner of $Path; inspect its contents and permissions before retrying."
    }
    foreach ($rule in $acl.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier])) {
        if ($rule.AccessControlType -eq 'Allow' -and $trusted -notcontains $rule.IdentityReference.Value) {
            throw "Unexpected access grant on $Path; existing data was not used or overwritten."
        }
    }
}

function Test-Elevated {
    [CmdletBinding()]
    param()
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object -TypeName Security.Principal.WindowsPrincipal -ArgumentList $identity
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Invoke-Native {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$FilePath,
        [Parameter(Mandatory)][string[]]$Arguments
    )
    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $lines = @(& $FilePath @Arguments 2>&1 | ForEach-Object { [string]$_ })
        $code = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $previous
    }
    return [pscustomobject]@{ ExitCode = $code; Output = ($lines -join [Environment]::NewLine) }
}

function Test-PortableComputer {
    [CmdletBinding()]
    param()
    $portableTypes = @(8, 9, 10, 11, 12, 14, 18, 21, 30, 31, 32)
    $desktopTypes = @(3, 4, 5, 6, 7, 13, 15, 16, 17, 23, 24, 35, 36)
    $types = @()
    try {
        $types = @((Get-CimInstance -ClassName Win32_SystemEnclosure -ErrorAction Stop).ChassisTypes)
    }
    catch {
        Write-Log -Level WARN -Message ('Could not read the chassis type: {0}' -f $_.Exception.Message)
    }
    foreach ($type in $types) {
        if ($portableTypes -contains [int]$type) { return $true }
    }
    foreach ($type in $types) {
        if ($desktopTypes -contains [int]$type) { return $false }
    }
    try { return (@(Get-CimInstance -ClassName Win32_Battery -ErrorAction Stop).Count -gt 0) }
    catch {
        Write-Log -Level WARN -Message 'Battery status unknown; retaining portable power settings.'
        return $true
    }
}

function Get-SystemDriveMediaType {
    [CmdletBinding()]
    param()
    $letter = $env:SystemDrive.TrimEnd(':')
    try {
        $partition = Get-Partition -DriveLetter $letter -ErrorAction Stop
        $disk = Get-Disk -Number $partition.DiskNumber -ErrorAction Stop
        $physical = Get-PhysicalDisk -ErrorAction Stop | Where-Object { [string]$_.DeviceId -eq [string]$disk.Number } | Select-Object -First 1
        if ($null -eq $physical) { return 'Unknown' }
        return [string]$physical.MediaType
    }
    catch {
        Write-Log -Level WARN -Message ('Could not determine the system drive media type: {0}' -f $_.Exception.Message)
        return 'Unknown'
    }
}

function Get-TargetUserSid {
    [CmdletBinding()]
    param()
    $current = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    try {
        $userName = (Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop).UserName
        if (-not [string]::IsNullOrEmpty($userName)) {
            $account = New-Object -TypeName Security.Principal.NTAccount -ArgumentList $userName
            $sid = $account.Translate([Security.Principal.SecurityIdentifier]).Value
            $base = Open-RegistryBase -Hive 'Users'
            try {
                $root = $base.OpenSubKey($sid, $false)
                if ($null -ne $root) {
                    $root.Close()
                    return $sid
                }
            }
            finally {
                $base.Close()
            }
        }
    }
    catch {
        Write-Log -Level WARN -Message ('Could not resolve the signed-in user, using the current account: {0}' -f $_.Exception.Message)
    }
    return $current
}

# ----------------------------------------------------------------------------
# Registry primitives (always the 64-bit view, independent of host bitness)
# ----------------------------------------------------------------------------
function Open-RegistryBase {
    [CmdletBinding()]
    param([Parameter(Mandatory)][ValidateSet('LocalMachine', 'Users')][string]$Hive)
    $hiveEnum = if ($Hive -eq 'Users') { [Microsoft.Win32.RegistryHive]::Users } else { [Microsoft.Win32.RegistryHive]::LocalMachine }
    return [Microsoft.Win32.RegistryKey]::OpenBaseKey($hiveEnum, [Microsoft.Win32.RegistryView]::Registry64)
}

function Assert-HiveRoot {
    [CmdletBinding()]
    param([string]$Hive, [string]$SubKey)
    if ($Hive -ne 'Users') { return }
    $sid = $SubKey.Split('\')[0]
    $base = Open-RegistryBase -Hive 'Users'
    try {
        $root = $base.OpenSubKey($sid, $false)
        if ($null -eq $root) { throw ('The user registry hive for {0} is not loaded.' -f $sid) }
        $root.Close()
    }
    finally {
        $base.Close()
    }
}

function Get-RegistryValueState {
    [CmdletBinding()]
    param([string]$Hive, [string]$SubKey, [string]$Name)
    $base = Open-RegistryBase -Hive $Hive
    try {
        $key = $base.OpenSubKey($SubKey, $false)
        if ($null -eq $key) {
            return [pscustomobject]@{ KeyExists = $false; Existed = $false; Kind = ''; Value = $null }
        }
        try {
            if (@($key.GetValueNames()) -notcontains $Name) {
                return [pscustomobject]@{ KeyExists = $true; Existed = $false; Kind = ''; Value = $null }
            }
            $kind = $key.GetValueKind($Name)
            $value = $key.GetValue($Name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
            return [pscustomobject]@{ KeyExists = $true; Existed = $true; Kind = $kind.ToString(); Value = $value }
        }
        finally {
            $key.Close()
        }
    }
    finally {
        $base.Close()
    }
}

function Set-RegistryValueRaw {
    [CmdletBinding()]
    param([string]$Hive, [string]$SubKey, [string]$Name, [Microsoft.Win32.RegistryValueKind]$Kind, $Value)
    Assert-HiveRoot -Hive $Hive -SubKey $SubKey
    $base = Open-RegistryBase -Hive $Hive
    try {
        $key = $base.CreateSubKey($SubKey)
        try {
            $key.SetValue($Name, $Value, $Kind)
        }
        finally {
            $key.Close()
        }
    }
    finally {
        $base.Close()
    }
}

function Remove-RegistryValueRaw {
    [CmdletBinding()]
    param([string]$Hive, [string]$SubKey, [string]$Name)
    Assert-HiveRoot -Hive $Hive -SubKey $SubKey
    $base = Open-RegistryBase -Hive $Hive
    try {
        $key = $base.OpenSubKey($SubKey, $true)
        if ($null -ne $key) {
            try {
                $key.DeleteValue($Name, $false)
            }
            finally {
                $key.Close()
            }
        }
    }
    finally {
        $base.Close()
    }
}

function ConvertTo-DWordInt32 {
    [CmdletBinding()]
    param([Parameter(Mandatory)][long]$Value)
    if ($Value -lt [int]::MinValue -or $Value -gt [uint32]::MaxValue) {
        throw ('Value {0} is outside the DWORD range.' -f $Value)
    }
    if ($Value -gt [int]::MaxValue) { return [int]($Value - 4294967296) }
    return [int]$Value
}

# ----------------------------------------------------------------------------
# Baseline (original values) used by /undo
# ----------------------------------------------------------------------------
function Assert-BaselineEntry {
    param([Parameter(Mandatory)]$Entry)
    switch ($Entry.Type) {
        'Registry' {
            if ($Entry.Hive -notin @('LocalMachine','Users') -or -not $Entry.SubKey -or -not $Entry.Name -or $Entry.Existed -isnot [bool]) {
                throw 'Invalid registry baseline entry.'
            }
            if ($Entry.Existed -and ($Entry.Kind -notin @('String','ExpandString','MultiString','DWord','QWord','Binary','None') -or $null -eq $Entry.Value)) {
                throw 'Unrestorable registry baseline value.'
            }
            $key = 'Reg|{0}|{1}|{2}' -f $Entry.Hive,$Entry.SubKey,$Entry.Name
        }
        'Service' {
            if ($Entry.Name -ne 'SysMain' -or $Entry.StartMode -notin @('Auto','Manual','Disabled') -or $Entry.Delayed -isnot [bool] -or $Entry.WasRunning -isnot [bool]) {
                throw 'Invalid service baseline entry.'
            }
            $key = 'Service|' + $Entry.Name
        }
        'Power' {
            foreach ($id in @($Entry.Scheme,$Entry.SubGroup,$Entry.Setting)) { [void][guid]::Parse($id) }
            if ($Entry.Mode -notin @('AC','DC') -or $null -eq $Entry.Value) { throw 'Invalid power baseline entry.' }
            [void][int]$Entry.Value
            $key = 'Power|{0}|{1}|{2}|{3}' -f $Entry.Scheme,$Entry.SubGroup,$Entry.Setting,$Entry.Mode
        }
        'Nic' {
            if (-not $Entry.Name -or $Entry.Value -ne 'Enabled') { throw 'Invalid NIC baseline entry.' }
            $key = 'Nic|' + $Entry.Name
            if ($Entry.PSObject.Properties['InterfaceGuid']) {
                [void][guid]::Parse($Entry.InterfaceGuid)
                $key = 'Nic|' + $Entry.InterfaceGuid
            }
        }
        default { throw "Unknown baseline entry type: $($Entry.Type)" }
    }
    if ($Entry.Key -ne $key) { throw "Inconsistent baseline key: $($Entry.Key)" }
}

function Get-BaselineMachineId {
    $state = Get-RegistryValueState 'LocalMachine' 'SOFTWARE\Microsoft\Cryptography' 'MachineGuid'
    $id = [guid]::Parse($state.Value)
    if ($id -eq [guid]::Empty) { throw 'Windows installation identifier is unavailable.' }
    return $id
}

function Test-LegacyBaselineComputer {
    param($Document)
    $current = [Environment]::MachineName
    if ($Document.Computer -eq $current) { return $true }
    # The rename event records the old and new names in that order. Walk the
    # local chain backwards; a missing record must not authorize an import.
    $filter = @{ LogName = 'System'; ProviderName = 'EventLog'; Id = $script:RenameEventId; StartTime = ([datetimeoffset]$Document.Updated).LocalDateTime }
    $events = Get-WinEvent -FilterHashtable $filter -ErrorAction Stop
    foreach ($record in $events) {
        if ($record.Properties.Count -lt 2 -or $record.Properties[1].Value -ne $current) { return $false }
        $current = $record.Properties[0].Value
        if ($current -eq $Document.Computer) { return $true }
    }
    return $false
}

function Import-Baseline {
    [CmdletBinding()]
    param()
    $script:Baseline = New-Object -TypeName 'System.Collections.Generic.List[object]'
    if (-not (Test-Path -LiteralPath $script:BaselineFile)) { return }
    try {
        $document = [IO.File]::ReadAllText($script:BaselineFile) | ConvertFrom-Json
        if ($document.Items -isnot [array]) { throw 'Invalid baseline item list.' }
        switch ($document.Version) {
            1 { if (-not (Test-LegacyBaselineComputer $document)) { throw 'Cannot verify the original computer name for this version 1 baseline.' } }
            2 { if ([guid]$document.MachineId -ne (Get-BaselineMachineId)) { throw 'Baseline belongs to a different Windows installation.' } }
            default { throw 'Unsupported baseline version.' }
        }
        $seen = @{}
        foreach ($item in @($document.Items)) {
            Assert-BaselineEntry $item
            if ($seen.ContainsKey($item.Key)) { throw "Duplicate baseline key: $($item.Key)" }
            $seen[$item.Key] = $true
            $script:Baseline.Add($item)
        }
        if ($document.Version -eq 1 -and $script:SecureState) { Save-Baseline }
    }
    catch {
        throw ('The baseline file {0} is unreadable ({1}). It was left untouched; repair or move it before running again.' -f $script:BaselineFile, $_.Exception.Message)
    }
}

function Save-Baseline {
    [CmdletBinding()]
    param()
    # @() on a generic List throws under Set-StrictMode 2 in Windows PowerShell 5.1.
    $items = @(foreach ($item in $script:Baseline) { $item })
    $document = [ordered]@{
        Version  = 2
        Updated  = (Get-Date).ToString('o')
        Computer = [Environment]::MachineName
        MachineId = (Get-BaselineMachineId).ToString()
        Items    = $items
    }
    $json = ConvertTo-Json -InputObject $document -Depth 6
    $temporary = $script:BaselineFile + '.' + [guid]::NewGuid().ToString('N') + '.tmp'
    try {
        [IO.File]::WriteAllText($temporary, $json, [Text.UTF8Encoding]::new($false))
        if ($script:SecureState) {
            $acl = Get-Acl -LiteralPath $temporary
            $acl.SetOwner([Security.Principal.SecurityIdentifier]'S-1-5-32-544')
            Set-Acl -LiteralPath $temporary -AclObject $acl
            Assert-PrivateStatePath -Path $temporary
        }
        if ([IO.File]::Exists($script:BaselineFile)) {
            [IO.File]::Replace($temporary, $script:BaselineFile, [System.Management.Automation.Language.NullString]::Value)
        } else { [IO.File]::Move($temporary, $script:BaselineFile) }
    } finally { [IO.File]::Delete($temporary) }
}

function Add-Baseline {
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Entry)
    foreach ($existing in $script:Baseline) {
        if ($existing.Key -eq $Entry['Key']) { return }
        if ($Entry['Type'] -eq 'Nic' -and $existing.Key -eq ('Nic|{0}' -f $Entry['Name'])) {
            throw 'Cannot identify the adapter in the pending name-only backup; resolve it before changing this adapter.'
        }
    }
    $script:Baseline.Add([pscustomobject]$Entry)
    try { Save-Baseline }
    catch { $script:Baseline.RemoveAt($script:Baseline.Count - 1); throw }
}

# ----------------------------------------------------------------------------
# Tweak primitives
# ----------------------------------------------------------------------------
function Set-TweakRegistry {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Id, [Parameter(Mandatory)][string]$Description, [Parameter(Mandatory)][ValidateSet('LocalMachine', 'Users')][string]$Hive, [Parameter(Mandatory)][string]$SubKey, [Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][Microsoft.Win32.RegistryValueKind]$Kind, [Parameter(Mandatory)]$Value, [switch]$RequireKey)
    try {
        $desired = if ($Kind -eq [Microsoft.Win32.RegistryValueKind]::DWord) { ConvertTo-DWordInt32 -Value $Value } else { [string]$Value }
        $current = Get-RegistryValueState -Hive $Hive -SubKey $SubKey -Name $Name
        if ($current.Existed -and ($null -eq $current.Value -or $current.Kind -eq 'Unknown')) { throw 'Original registry value cannot be backed up.' }
        if ($RequireKey -and -not $current.KeyExists) {
            Add-Result -Id $Id -Description $Description -Status Skipped -Detail 'registry key is not present on this system'
            return
        }
        if ($current.Existed -and $current.Kind -eq $Kind.ToString() -and ([string]$current.Value) -eq ([string]$desired)) {
            Add-Result -Id $Id -Description $Description -Status Skipped -Detail 'already set'
            return
        }
        if ($script:Opt['DryRun']) {
            Add-Result -Id $Id -Description $Description -Status DryRun -Detail ('would set {0} to {1}' -f $Name, $desired)
            return
        }
        Add-Baseline -Entry @{
            Key = ('Reg|{0}|{1}|{2}' -f $Hive, $SubKey, $Name); Type = 'Registry'; Hive = $Hive; SubKey = $SubKey
            Name = $Name; Existed = [bool]$current.Existed; Kind = [string]$current.Kind; Value = $current.Value
        }
        Set-RegistryValueRaw -Hive $Hive -SubKey $SubKey -Name $Name -Kind $Kind -Value $desired
        $after = Get-RegistryValueState -Hive $Hive -SubKey $SubKey -Name $Name
        if (-not $after.Existed -or ([string]$after.Value) -ne ([string]$desired)) {
            throw ('read-back after writing returned {0}' -f $after.Value)
        }
        Add-Result -Id $Id -Description $Description -Status Applied -Detail ('{0} = {1}' -f $Name, $desired)
    }
    catch {
        Add-Result -Id $Id -Description $Description -Status Failed -Detail $_.Exception.Message
    }
}

function Get-ActiveSchemeGuid {
    [CmdletBinding()]
    param()
    $result = Invoke-Native -FilePath $script:PowerCfg -Arguments @('/getactivescheme')
    if ($result.ExitCode -ne 0) {
        throw ('powercfg /getactivescheme failed (exit {0}): {1}' -f $result.ExitCode, $result.Output)
    }
    $match = [regex]::Match($result.Output, '[0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}')
    if (-not $match.Success) { throw ('Could not find the active power scheme GUID in: {0}' -f $result.Output) }
    return $match.Value.ToLowerInvariant()
}

function Get-PowerSettingIndex {
    [CmdletBinding()]
    param([string]$Scheme, [string]$SubGroup, [string]$Setting)
    $result = Invoke-Native -FilePath $script:PowerCfg -Arguments @('/query', $Scheme, $SubGroup, $Setting)
    if ($result.ExitCode -ne 0) { return $null }
    # The last two hex numbers are the current AC and DC indexes; this avoids parsing localized labels.
    $hex = @([regex]::Matches($result.Output, '0x[0-9a-fA-F]+'))
    if ($hex.Count -lt 2) { return $null }
    return [pscustomobject]@{
        AC = [Convert]::ToInt32($hex[$hex.Count - 2].Value.Substring(2), 16)
        DC = [Convert]::ToInt32($hex[$hex.Count - 1].Value.Substring(2), 16)
    }
}

function Set-PowerValue {
    [CmdletBinding()]
    param([string]$Scheme, [string]$SubGroup, [string]$Setting, [Parameter(Mandatory)][ValidateSet('AC', 'DC')][string]$Mode, [int]$Value)
    $verb = if ($Mode -eq 'AC') { '/setacvalueindex' } else { '/setdcvalueindex' }
    $result = Invoke-Native -FilePath $script:PowerCfg -Arguments @($verb, $Scheme, $SubGroup, $Setting, [string]$Value)
    if ($result.ExitCode -ne 0) {
        throw ('powercfg {0} failed (exit {1}): {2}' -f $verb, $result.ExitCode, $result.Output.Trim())
    }
}

function Set-TweakPower {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Id, [Parameter(Mandatory)][string]$Description, [Parameter(Mandatory)][string]$SubGroup, [Parameter(Mandatory)][string]$Setting, [Parameter(Mandatory)][string[]]$Modes, [Parameter(Mandatory)][int]$Value)
    try {
        $scheme = Get-ActiveSchemeGuid
        $current = Get-PowerSettingIndex -Scheme $scheme -SubGroup $SubGroup -Setting $Setting
        if ($null -eq $current) {
            Add-Result -Id $Id -Description $Description -Status Skipped -Detail 'this power setting is not exposed on this system'
            return
        }
        foreach ($mode in $Modes) {
            $resultId = '{0}-{1}' -f $Id, $mode.ToLowerInvariant()
            $label = '{0} ({1})' -f $Description, $mode
            $currentValue = [int]$current.$mode
            if ($currentValue -eq $Value) {
                Add-Result -Id $resultId -Description $label -Status Skipped -Detail 'already set'
                continue
            }
            if ($script:Opt['DryRun']) {
                Add-Result -Id $resultId -Description $label -Status DryRun -Detail ('would change {0} to {1}' -f $currentValue, $Value)
                continue
            }
            Add-Baseline -Entry @{
                Key = ('Power|{0}|{1}|{2}|{3}' -f $scheme, $SubGroup, $Setting, $mode); Type = 'Power'; Scheme = $scheme
                SubGroup = $SubGroup; Setting = $Setting; Mode = $mode; Value = $currentValue
            }
            Set-PowerValue -Scheme $scheme -SubGroup $SubGroup -Setting $Setting -Mode $mode -Value $Value
            $script:PowerSchemesToApply[$scheme] = $true
            $check = Get-PowerSettingIndex -Scheme $scheme -SubGroup $SubGroup -Setting $Setting
            if ($null -eq $check -or [int]$check.$mode -ne $Value) {
                throw ('read-back of the {0} value did not match' -f $mode)
            }
            Add-Result -Id $resultId -Description $label -Status Applied -Detail ('{0} -> {1}' -f $currentValue, $Value)
        }
    }
    catch {
        Add-Result -Id $Id -Description $Description -Status Failed -Detail $_.Exception.Message
    }
}

function Invoke-PowerApply {
    [CmdletBinding()]
    param()
    if ($script:PowerSchemesToApply.Count -eq 0) { return }
    $active = Get-ActiveSchemeGuid
    foreach ($scheme in @($script:PowerSchemesToApply.Keys)) {
        if ($scheme -ne $active) {
            Write-Log -Level INFO -Message ('Power scheme {0} is not active; its values apply when it is selected.' -f $scheme)
            continue
        }
        $result = Invoke-Native -FilePath $script:PowerCfg -Arguments @('/setactive', $scheme)
        if ($result.ExitCode -ne 0) {
            Add-Result -Id 'power-apply' -Description 'Re-activate the power scheme' -Status Failed -Detail ('exit {0}: {1}' -f $result.ExitCode, $result.Output.Trim())
        }
        else {
            Write-Log -Level INFO -Message 'Power scheme re-activated so the new values take effect.'
        }
    }
    $script:PowerSchemesToApply = @{}
}

function Set-ServiceStartMode {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][ValidateSet('auto', 'delayed-auto', 'demand', 'disabled')][string]$Mode
    )
    $sc = Join-Path -Path $env:SystemRoot -ChildPath 'System32\sc.exe'
    $result = Invoke-Native -FilePath $sc -Arguments @('config', $Name, 'start=', $Mode)
    if ($result.ExitCode -ne 0) {
        throw ('sc.exe config failed (exit {0}): {1}' -f $result.ExitCode, $result.Output.Trim())
    }
}

# ----------------------------------------------------------------------------
# System restore point
# ----------------------------------------------------------------------------
function Get-LatestRestoreSequence {
    [CmdletBinding()]
    param()
    try {
        $points = @(Get-ComputerRestorePoint -ErrorAction Stop)
    }
    catch {
        Write-Log -Level WARN -Message ('Could not list restore points: {0}' -f $_.Exception.Message)
        return 0
    }
    if ($points.Count -eq 0) { return 0 }
    return [int](($points | Measure-Object -Property SequenceNumber -Maximum).Maximum)
}

function Get-TweakRestoreDrive {
    [CmdletBinding()]
    param()
    $drive = [string]$env:SystemDrive
    if ([string]::IsNullOrWhiteSpace($drive)) {
        throw 'The SystemDrive environment variable is empty.'
    }
    if (-not $drive.EndsWith('\')) {
        $drive = $drive + '\'
    }
    return $drive
}

function Enable-TweakSystemRestore {
    [CmdletBinding()]
    param()
    if ($null -eq (Get-Command -Name Enable-ComputerRestore -ErrorAction SilentlyContinue)) {
        throw 'Enable-ComputerRestore is not available on this system.'
    }
    $drive = Get-TweakRestoreDrive
    Write-Log -Level INFO -Message ('Enabling System Restore on {0}.' -f $drive)
    Enable-ComputerRestore -Drive $drive -ErrorAction Stop
}

function Invoke-TweakCheckpoint {
    [CmdletBinding()]
    param()
    Checkpoint-Computer -Description $script:RestorePointName -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop | Out-Null
}

function New-TweakRestorePoint {
    [CmdletBinding()]
    param()
    if ($null -eq (Get-Command -Name Checkpoint-Computer -ErrorAction SilentlyContinue)) {
        throw 'Checkpoint-Computer is not available on this system.'
    }
    $before = Get-LatestRestoreSequence
    # System Protection is off on many installs. Enable it so the checkpoint
    # can run, then keep going if Windows already has a restore point.
    try {
        Enable-TweakSystemRestore
    }
    catch {
        Write-Log -Level WARN -Message ('Could not enable System Restore: {0}' -f $_.Exception.Message)
    }
    $checkpointError = $null
    try {
        Invoke-TweakCheckpoint
    }
    catch {
        $checkpointError = $_
        Write-Log -Level WARN -Message ('Restore point creation failed: {0}' -f $_.Exception.Message)
        try {
            Enable-TweakSystemRestore
            Invoke-TweakCheckpoint
            $checkpointError = $null
        }
        catch {
            $checkpointError = $_
        }
    }
    $after = Get-LatestRestoreSequence
    if ($after -gt $before) {
        return $after
    }
    # Do not temporarily override machine-wide restore frequency: interruption
    # could leave the override behind. Reuse the restore point Windows kept.
    if ($after -gt 0) {
        Write-Log -Level WARN -Message ('Windows kept the existing restore point (sequence number {0}) because a new checkpoint was not recorded.' -f $after)
        return $after
    }
    if ($null -ne $checkpointError) {
        throw $checkpointError
    }
    throw 'Checkpoint-Computer finished without an error but no restore point was recorded.'
}

# ----------------------------------------------------------------------------
# Tweak steps
# ----------------------------------------------------------------------------
function Invoke-StepGpuScheduling {
    [CmdletBinding()]
    param()
    if ($script:OsBuild -lt $script:Windows10Build2004) {
        Add-Result -Id 'hags' -Description 'Hardware-accelerated GPU scheduling' -Status Skipped -Detail ('needs Windows 10 version {0} (build {1}) or later; this is build {2}' -f $script:Windows10Version2004, $script:Windows10Build2004, $script:OsBuild)
        return
    }
    Set-TweakRegistry -Id 'hags' -Description 'Hardware-accelerated GPU scheduling (HwSchMode = 2)' -Hive LocalMachine `
        -SubKey 'SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name 'HwSchMode' -Kind DWord -Value 2
    Write-Log -Level INFO -Message 'GPU scheduling only takes effect when the GPU and driver support it (WDDM 2.7 or later).'
    $script:NeedsRestart = $true
}

function Invoke-StepMmcss {
    [CmdletBinding()]
    param()
    $profileKey = 'SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'
    Set-TweakRegistry -Id 'network-throttling' -Description 'Disable multimedia network throttling (NetworkThrottlingIndex)' -Hive LocalMachine `
        -SubKey $profileKey -Name 'NetworkThrottlingIndex' -Kind DWord -Value $script:NetworkThrottlingOff
    Set-TweakRegistry -Id 'system-responsiveness' -Description 'Reserve 10 percent CPU for background tasks (SystemResponsiveness)' -Hive LocalMachine `
        -SubKey $profileKey -Name 'SystemResponsiveness' -Kind DWord -Value 10
    # Microsoft documents GPU Priority as unused and treats Priority as 2 whenever the category is High, so only the category is set.
    Set-TweakRegistry -Id 'games-scheduling' -Description 'Games task scheduling category High (MMCSS)' -Hive LocalMachine `
        -SubKey ($profileKey + '\Tasks\Games') -Name 'Scheduling Category' -Kind String -Value 'High' -RequireKey
}

function Invoke-StepNicPower {
    [CmdletBinding()]
    param()
    $description = 'Network adapter power saving off'
    if ($script:IsPortable) {
        Add-Result -Id 'nic-power' -Description $description -Status Skipped -Detail 'portable computer detected; adapter power saving is kept to protect battery life'
        return
    }
    if ($script:Opt['DryRun'] -and -not (Test-Elevated)) {
        Add-Result -Id 'nic-power' -Description $description -Status Skipped -Detail 'power-management inspection requires an elevated dry run'
        return
    }
    $adapters = @(Get-NetAdapter -Physical -ErrorAction Stop | Where-Object { [string]$_.Status -eq 'Up' })
    if ($adapters.Count -eq 0) {
        Add-Result -Id 'nic-power' -Description $description -Status Skipped -Detail 'no connected physical network adapters'
        return
    }
    foreach ($adapter in $adapters) {
        $name = [string]$adapter.Name
        $id = 'nic-power:' + $name
        $label = '{0} ({1})' -f $description, $name
        try {
            $literalName = [WildcardPattern]::Escape($name)
            $power = Get-NetAdapterPowerManagement -Name $literalName -ErrorAction Stop
            if ($null -eq $power) {
                Add-Result -Id $id -Description $label -Status Skipped -Detail 'adapter does not expose power management'
                continue
            }
            $state = [string]$power.AllowComputerToTurnOffDevice
            if ($state -ne 'Enabled') {
                Add-Result -Id $id -Description $label -Status Skipped -Detail ('setting is {0}' -f $state)
                continue
            }
            if ($script:Opt['DryRun']) {
                Add-Result -Id $id -Description $label -Status DryRun -Detail 'would disable AllowComputerToTurnOffDevice'
                continue
            }
            Add-Baseline -Entry @{ Key = ('Nic|{0}' -f $adapter.InterfaceGuid); Type = 'Nic'; Name = $name; InterfaceGuid = [string]$adapter.InterfaceGuid; Value = $state }
            Write-Log -Level INFO -Message ('Changing this setting restarts adapter {0}; the connection drops for a few seconds.' -f $name)
            $power.AllowComputerToTurnOffDevice = 'Disabled'
            $power | Set-NetAdapterPowerManagement -ErrorAction Stop
            $after = [string](Get-NetAdapterPowerManagement -Name $literalName -ErrorAction Stop).AllowComputerToTurnOffDevice
            if ($after -ne 'Disabled') { throw ('the driver still reports {0}' -f $after) }
            Add-Result -Id $id -Description $label -Status Applied
        }
        catch {
            Add-Result -Id $id -Description $label -Status Failed -Detail $_.Exception.Message
        }
    }
}

function Invoke-StepPagingExecutive {
    [CmdletBinding()]
    param()
    $description = 'Keep kernel code in RAM (DisablePagingExecutive)'
    if ($script:RamGb -lt 16) {
        Add-Result -Id 'paging-executive' -Description $description -Status Skipped -Detail ('needs 16 GB RAM or more; found {0} GB' -f $script:RamGb)
        return
    }
    Set-TweakRegistry -Id 'paging-executive' -Description $description -Hive LocalMachine `
        -SubKey 'SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management' -Name 'DisablePagingExecutive' -Kind DWord -Value 1
    $script:NeedsRestart = $true
}

function Invoke-StepMenuDelay {
    [CmdletBinding()]
    param()
    $sid = Get-TargetUserSid
    Write-Log -Level INFO -Message ('Per-user setting is applied to the profile of {0}.' -f $sid)
    Set-TweakRegistry -Id 'menu-show-delay' -Description 'Menu show delay 0 ms (MenuShowDelay)' -Hive Users `
        -SubKey ('{0}\Control Panel\Desktop' -f $sid) -Name 'MenuShowDelay' -Kind String -Value '0'
    $script:NeedsSignOut = $true
}

function Invoke-StepUsbSuspend {
    [CmdletBinding()]
    param()
    $modes = @('AC')
    if ($script:IsPortable) {
        Write-Log -Level INFO -Message 'Portable computer: USB selective suspend stays enabled on battery.'
    }
    else {
        $modes += 'DC'
    }
    Set-TweakPower -Id 'usb-selective-suspend' -Description 'USB selective suspend off' -SubGroup $script:GuidSubUsb `
        -Setting $script:GuidUsbSelectiveSuspend -Modes $modes -Value 0
}

function Invoke-StepMouse {
    [CmdletBinding()]
    param()
    $sid = Get-TargetUserSid
    $key = '{0}\Control Panel\Mouse' -f $sid
    Set-TweakRegistry -Id 'mouse-speed' -Description 'Pointer acceleration off (MouseSpeed)' -Hive Users -SubKey $key -Name 'MouseSpeed' -Kind String -Value '0'
    Set-TweakRegistry -Id 'mouse-threshold1' -Description 'Pointer acceleration off (MouseThreshold1)' -Hive Users -SubKey $key -Name 'MouseThreshold1' -Kind String -Value '0'
    Set-TweakRegistry -Id 'mouse-threshold2' -Description 'Pointer acceleration off (MouseThreshold2)' -Hive Users -SubKey $key -Name 'MouseThreshold2' -Kind String -Value '0'
    $script:NeedsSignOut = $true
}

function Invoke-StepCpuMinState {
    [CmdletBinding()]
    param()
    Set-TweakPower -Id 'cpu-min-state' -Description 'Minimum processor state 100 percent' -SubGroup $script:GuidSubProcessor `
        -Setting $script:GuidProcThrottleMin -Modes @('AC') -Value 100
}

function Invoke-StepSysMain {
    [CmdletBinding()]
    param()
    $id = 'sysmain'
    $description = 'Disable SysMain (Superfetch)'
    $media = Get-SystemDriveMediaType
    if ($media -ne 'SSD') {
        Add-Result -Id $id -Description $description -Status Skipped -Detail ('system drive media type is {0}, not a confirmed SSD' -f $media)
        return
    }
    if ($script:RamGb -lt 8) {
        Add-Result -Id $id -Description $description -Status Skipped -Detail ('needs 8 GB RAM or more; found {0} GB' -f $script:RamGb)
        return
    }
    $service = Get-CimInstance -ClassName Win32_Service -Filter "Name='SysMain'" -ErrorAction Stop
    if ($null -eq $service) {
        Add-Result -Id $id -Description $description -Status Skipped -Detail 'service not present'
        return
    }
    if ($service.StartMode -eq 'Disabled' -and $service.State -eq 'Stopped') {
        Add-Result -Id $id -Description $description -Status Skipped -Detail 'already disabled'
        return
    }
    if ($script:Opt['DryRun']) {
        Add-Result -Id $id -Description $description -Status DryRun -Detail ('would disable the service (start mode is {0})' -f $service.StartMode)
        return
    }
    if ($service.StartMode -eq 'Disabled' -and -not ($script:Baseline | Where-Object Key -eq 'Service|SysMain')) {
        throw 'SysMain is already disabled but not stopped; no original service baseline exists for a reversible stop.'
    }
    $delayed = $false
    if (@($service.PSObject.Properties.Name) -contains 'DelayedAutoStart') { $delayed = [bool]$service.DelayedAutoStart }
    Add-Baseline -Entry @{
        Key = 'Service|SysMain'; Type = 'Service'; Name = 'SysMain'; StartMode = [string]$service.StartMode
        Delayed = $delayed; WasRunning = ([string]$service.State -eq 'Running')
    }
    if ($service.StartMode -ne 'Disabled') { Set-ServiceStartMode -Name 'SysMain' -Mode 'disabled' }
    if ([string]$service.State -ne 'Stopped') {
        try {
            Stop-Service -Name 'SysMain' -ErrorAction Stop
        }
        catch {
            throw ('SysMain was disabled but could not be stopped: {0}' -f $_.Exception.Message)
        }
    }
    $after = Get-CimInstance -ClassName Win32_Service -Filter "Name='SysMain'" -ErrorAction Stop
    if ($after.StartMode -ne 'Disabled' -or $after.State -ne 'Stopped') { throw ('SysMain is {0}/{1} after the change' -f $after.StartMode,$after.State) }
    Add-Result -Id $id -Description $description -Status Applied
}

function Invoke-StepTdr {
    [CmdletBinding()]
    param()
    $key = 'SYSTEM\CurrentControlSet\Control\GraphicsDrivers'
    Write-Log -Level WARN -Message 'Microsoft documents the TDR keys as driver-development settings and advises end users not to change them.'
    Set-TweakRegistry -Id 'tdr-delay' -Description 'GPU timeout 10 s (TdrDelay, default 2)' -Hive LocalMachine -SubKey $key -Name 'TdrDelay' -Kind DWord -Value 10
    Set-TweakRegistry -Id 'tdr-ddi-delay' -Description 'GPU driver wait 10 s (TdrDdiDelay, default 5)' -Hive LocalMachine -SubKey $key -Name 'TdrDdiDelay' -Kind DWord -Value 10
    $script:NeedsRestart = $true
}

# ----------------------------------------------------------------------------
# Undo
# ----------------------------------------------------------------------------
function Restore-RegistryEntry {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Entry)
    if (-not [bool]$Entry.Existed) {
        Remove-RegistryValueRaw -Hive ([string]$Entry.Hive) -SubKey ([string]$Entry.SubKey) -Name ([string]$Entry.Name)
        if ((Get-RegistryValueState $Entry.Hive $Entry.SubKey $Entry.Name).Existed) { throw 'Registry value still present after removal.' }
        return
    }
    $kind = [Enum]::Parse([Microsoft.Win32.RegistryValueKind], [string]$Entry.Kind)
    switch ($kind.ToString()) {
        'DWord' { $value = ConvertTo-DWordInt32 $Entry.Value }
        'QWord' { $value = [long]$Entry.Value }
        'Binary' { $value = [byte[]]$Entry.Value }
        'None' { $value = [byte[]]$Entry.Value }
        'MultiString' { $value = [string[]]$Entry.Value }
        'String' { $value = [string]$Entry.Value }
        'ExpandString' { $value = [string]$Entry.Value }
        default { throw "Unsupported registry type: $kind" }
    }
    Set-RegistryValueRaw -Hive ([string]$Entry.Hive) -SubKey ([string]$Entry.SubKey) -Name ([string]$Entry.Name) -Kind $kind -Value $value
    $after = Get-RegistryValueState $Entry.Hive $Entry.SubKey $Entry.Name
    if (-not $after.Existed -or $after.Kind -ne $kind.ToString() -or
        -not [Collections.StructuralComparisons]::StructuralEqualityComparer.Equals($value, $after.Value)) {
        throw 'Registry value or type differs after restore.'
    }
}

function Restore-PowerEntry {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Entry)
    Set-PowerValue -Scheme ([string]$Entry.Scheme) -SubGroup ([string]$Entry.SubGroup) -Setting ([string]$Entry.Setting) `
        -Mode ([string]$Entry.Mode) -Value ([int]$Entry.Value)
    $script:PowerSchemesToApply[[string]$Entry.Scheme] = $true
    $after = Get-PowerSettingIndex $Entry.Scheme $Entry.SubGroup $Entry.Setting
    $mode = [string]$Entry.Mode
    if ($null -eq $after -or $after.$mode -ne $Entry.Value) { throw 'Power setting differs after restore.' }
}

function Restore-ServiceEntry {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Entry)
    $mode = switch ([string]$Entry.StartMode) {
        'Auto' { if ([bool]$Entry.Delayed) { 'delayed-auto' } else { 'auto' } }
        'Manual' { 'demand' }
        'Disabled' { 'disabled' }
        default { throw ('Unsupported recorded start mode {0}.' -f $Entry.StartMode) }
    }
    Set-ServiceStartMode -Name ([string]$Entry.Name) -Mode $mode
    if ([bool]$Entry.WasRunning -and $mode -ne 'disabled') {
        Start-Service -Name ([string]$Entry.Name) -ErrorAction Stop
    }
}

function Restore-NicEntry {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Entry)
    if (-not $Entry.PSObject.Properties['InterfaceGuid'] -or [string]::IsNullOrWhiteSpace([string]$Entry.InterfaceGuid)) {
        throw 'Baseline NIC entry lacks InterfaceGuid; refusing a name-only restore.'
    }
    $adapters = @(Get-NetAdapter -IncludeHidden -ErrorAction Stop | Where-Object { [guid]$_.InterfaceGuid -eq [guid]$Entry.InterfaceGuid })
    if ($adapters.Count -ne 1) { throw "Original adapter unavailable: $($Entry.InterfaceGuid)" }
    $name = [WildcardPattern]::Escape($adapters[0].Name)
    $power = Get-NetAdapterPowerManagement -Name $name -IncludeHidden -ErrorAction Stop
    if ([string]$power.AllowComputerToTurnOffDevice -eq [string]$Entry.Value) { return }
    $power.AllowComputerToTurnOffDevice = [string]$Entry.Value
    $power | Set-NetAdapterPowerManagement -ErrorAction Stop
    if ([string](Get-NetAdapterPowerManagement -Name $name -IncludeHidden -ErrorAction Stop).AllowComputerToTurnOffDevice -ne [string]$Entry.Value) {
        throw 'Network adapter setting differs after restore.'
    }
}

function Invoke-Undo {
    [CmdletBinding()]
    param()
    $entries = $script:Baseline.ToArray()
    if ($entries.Count -eq 0) {
        Write-Log -Level WARN -Message ('Nothing to undo: no recorded values were found in {0}.' -f $script:BaselineFile)
        return
    }
    Write-Log -Level INFO -Message ('Restoring {0} recorded value(s).' -f $entries.Count)
    foreach ($entry in $entries) {
        $id = [string]$entry.Key
        try {
            if ($script:Opt['DryRun']) {
                Add-Result -Id $id -Description ('Restore {0}' -f $entry.Type) -Status DryRun -Detail 'would restore the recorded value'
                continue
            }
            switch ([string]$entry.Type) {
                'Registry' { Restore-RegistryEntry -Entry $entry }
                'Power' { Restore-PowerEntry -Entry $entry }
                'Service' { Restore-ServiceEntry -Entry $entry }
                'Nic' { Restore-NicEntry -Entry $entry }
                default { throw ('Unknown baseline entry type {0}.' -f $entry.Type) }
            }
            Add-Result -Id $id -Description ('Restore {0}' -f $entry.Type) -Status Restored
        }
        catch {
            Add-Result -Id $id -Description ('Restore {0}' -f $entry.Type) -Status Failed -Detail $_.Exception.Message
        }
    }
    if (-not $script:Opt['DryRun']) {
        try { Invoke-PowerApply }
        catch { Add-Result -Id 'power-apply' -Description 'Re-activate the power scheme' -Status Failed -Detail $_.Exception.Message }
        $failed = @($script:Results | Where-Object { $_.Status -eq 'Failed' })
        if ($failed.Count -eq 0) {
            $archive = Join-Path -Path $script:AppDir -ChildPath ('baseline_restored_{0}_{1}.json' -f (Get-Date -Format 'yyyyMMdd_HHmmss'), [guid]::NewGuid())
            [IO.File]::Move($script:BaselineFile, $archive)
            Write-Log -Level INFO -Message ('Baseline archived as {0}.' -f $archive)
        }
        else {
            $pending = @($entries | Where-Object {
                $_.Key -in $failed.Id -or ($_.Type -eq 'Power' -and 'power-apply' -in $failed.Id)
            })
            if ($pending.Count -lt $entries.Count) {
                $archive = Join-Path $script:AppDir ('baseline_partial_{0}.json' -f [guid]::NewGuid())
                [IO.File]::Copy($script:BaselineFile, $archive)
                $script:Baseline.Clear()
                foreach ($entry in $pending) { $script:Baseline.Add($entry) }
                Save-Baseline
            }
            Write-Log -Level WARN -Message 'Some values could not be restored; /undo will retry the outstanding entries.'
        }
    }
    $script:NeedsRestart = $true
}

# ----------------------------------------------------------------------------
# Main flow
# ----------------------------------------------------------------------------
function Enter-SingleInstance {
    [CmdletBinding()]
    param()
    $script:Mutex = New-Object -TypeName System.Threading.Mutex -ArgumentList @($false, 'Global\WindowsPerformanceTweaks')
    try {
        $script:MutexHeld = $script:Mutex.WaitOne(0)
    }
    catch [System.Threading.AbandonedMutexException] {
        $script:MutexHeld = $true
    }
    return $script:MutexHeld
}

function Wait-ForKey {
    [CmdletBinding()]
    param()
    if ($script:SkipPause) { return }
    if ($null -ne $script:Opt -and $script:Opt['NoPause']) { return }
    try {
        if ([Console]::IsInputRedirected) { return }  # &rem LINT:IGNORE-LINE E042
        Write-Host 'Press any key to close this window...'
        [void][Console]::ReadKey($true)
    }
    catch {
        Write-Log -Level INFO -Message ('Not waiting for a key press: {0}' -f $_.Exception.Message)
    }
}

function Show-Summary {
    [CmdletBinding()]
    param()
    $applied = @($script:Results | Where-Object { $_.Status -eq 'Applied' -or $_.Status -eq 'Restored' }).Count
    $skipped = @($script:Results | Where-Object { $_.Status -eq 'Skipped' }).Count
    $failed = @($script:Results | Where-Object { $_.Status -eq 'Failed' }).Count
    $dry = @($script:Results | Where-Object { $_.Status -eq 'DryRun' }).Count
    Write-Log -Level INFO -Message ('Summary: {0} applied, {1} skipped, {2} failed, {3} dry-run.' -f $applied, $skipped, $failed, $dry)
    foreach ($item in @($script:Results | Where-Object { $_.Status -eq 'Failed' })) {
        Write-Log -Level ERROR -Message ('Failed: {0} - {1}' -f $item.Description, $item.Detail)
    }
    if ($failed -gt 0) {
        Write-Log -Level WARN -Message 'Finished with errors. Review the messages above or the log file.'
    }
    elseif ($dry -gt 0) {
        Write-Log -Level INFO -Message 'Dry run complete. Nothing was changed.'
    }
    else {
        Write-Log -Level OK -Message 'Finished without errors.'
    }
    if ($script:NeedsRestart -and $dry -eq 0) {
        Write-Log -Level INFO -Message 'Restart Windows for all changes to take effect.'
    }
    if ($script:NeedsSignOut -and -not $script:NeedsRestart -and $dry -eq 0) {
        Write-Log -Level INFO -Message 'Sign out and back in for the per-user changes to take effect.'
    }
    if ($null -ne $script:LogFile) {
        Write-Log -Level INFO -Message ('Log file: {0}' -f $script:LogFile)
    }
    Write-Log -Level INFO -Message 'To revert the changes made by this script, run it again with /undo.'
}

function Invoke-Main {
    [CmdletBinding()]
    param()
    $script:Opt = ConvertFrom-ArgumentString -Text $script:CommandOptions
    $opt = $script:Opt

    if ($opt['Help'] -or $opt['Unknown'].Count -gt 0) {
        if ($opt['Unknown'].Count -gt 0) {
            Write-Host ('Unknown option(s): {0}' -f ($opt['Unknown'] -join ' ')) -ForegroundColor Red
        }
        Show-Usage
        $script:ExitCode = if ($opt['Unknown'].Count -gt 0) { 2 } else { 0 }
        return
    }

    if ($ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage') {
        Write-Log -Level ERROR -Message ('PowerShell is running in {0} mode (for example under an application control policy); this script needs FullLanguage.' -f $ExecutionContext.SessionState.LanguageMode)
        $script:ExitCode = 3
        return
    }
    if ($PSVersionTable.PSVersion.Major -lt 5) {
        Write-Log -Level ERROR -Message 'Windows PowerShell 5.1 or later is required.'
        $script:ExitCode = 3
        return
    }

    $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
    $script:OsBuild = [int]$os.BuildNumber
    if ([int]$os.ProductType -ne 1 -or $script:OsBuild -lt $script:Windows10MinBuild) {
        Write-Log -Level ERROR -Message ('Only Windows 10 and Windows 11 client editions are supported (found {0}, build {1}).' -f $os.Caption, $script:OsBuild)
        $script:ExitCode = 3
        return
    }

    if (-not $opt['DryRun'] -and -not (Test-Elevated)) {
        if ($opt['NoElevate']) {
            Write-Log -Level ERROR -Message 'Administrator rights are required. Run this script as administrator.'
            $script:ExitCode = 4
            return
        }
        Write-Log -Level INFO -Message 'Administrator rights are required. Requesting elevation (UAC prompt)...'
        try {
            $startArgs = @{ FilePath = $script:Launcher; Verb = 'RunAs' }
            if ($script:Launcher -like '*.ps1') {
                # Always relaunch with Windows PowerShell 5.1; $PSHOME under pwsh is not powershell.exe.
                $windowsPowerShell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
                if (-not (Test-Path -LiteralPath $windowsPowerShell)) { throw "Windows PowerShell is unavailable: $windowsPowerShell" }
                $startArgs.FilePath = $windowsPowerShell
                $startArgs.ArgumentList = '-NoProfile -File "{0}" {1}' -f $script:Launcher, $script:CommandOptions
            } elseif ($script:CommandOptions) { $startArgs.ArgumentList = $script:CommandOptions }
            $child = Start-Process @startArgs -Wait -PassThru
            $script:SkipPause = $true
            $script:ExitCode = $child.ExitCode
        }
        catch {
            Write-Log -Level ERROR -Message ('Elevation failed or was cancelled: {0}' -f $_.Exception.Message)
            $script:ExitCode = 4
        }
        return
    }

    if (-not $opt['DryRun'] -and -not (Enter-SingleInstance)) {
        Write-Log -Level ERROR -Message 'Another instance of this script is already running.'
        $script:ExitCode = 3
        return
    }

    try {
        if (-not $opt['DryRun']) {
            Set-AdminOnlyDirectory -Path $script:AppDir
            $logs = Join-Path $script:AppDir 'logs'
            Set-AdminOnlyDirectory -Path $logs
            $script:SecureState = $true
            $script:LogFile = Join-Path $logs ('optimize_{0}_{1}.log' -f (Get-Date -Format 'yyyyMMdd_HHmmss'), [guid]::NewGuid())
            if (Test-Path -LiteralPath $script:BaselineFile) {
                Repair-PrivateStateFile -Path $script:BaselineFile
            }
        } elseif ($opt['Undo'] -and (Test-Path -LiteralPath $script:BaselineFile)) {
            Assert-PrivateStatePath $script:AppDir
            Assert-PrivateStatePath $script:BaselineFile
        }
    }
    catch {
        Write-Log -Level ERROR -Message ('Cannot create {0}: {1}' -f $script:AppDir, $_.Exception.Message)
        $script:ExitCode = 3
        return
    }

    $computer = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
    $bytesPerGiB = 1073741824
    $script:RamGb = [math]::Round(([double]$computer.TotalPhysicalMemory) / $bytesPerGiB, 1)
    $script:IsPortable = Test-PortableComputer

    Write-Log -Level INFO -Message ('Windows performance tweaks {0}' -f $script:Version)
    Write-Log -Level INFO -Message ('{0}, build {1}, PowerShell {2}, 64-bit process: {3}' -f $os.Caption, $script:OsBuild, $PSVersionTable.PSVersion, [Environment]::Is64BitProcess)
    Write-Log -Level INFO -Message ('User {0}, RAM {1} GB, portable computer: {2}' -f [Security.Principal.WindowsIdentity]::GetCurrent().Name, $script:RamGb, $script:IsPortable)
    Write-Log -Level INFO -Message ('Options: {0}' -f (($opt.Keys | Where-Object { $opt[$_] -is [bool] -and $opt[$_] } | Sort-Object) -join ', '))

    if (-not $opt['DryRun'] -or $opt['Undo']) { Import-Baseline }

    if ($opt['Undo']) {
        Invoke-Undo
        Show-Summary
        $script:ExitCode = if (@($script:Results | Where-Object { $_.Status -eq 'Failed' }).Count -gt 0) { 1 } else { 0 }
        return
    }

    if ($opt['DryRun']) {
        Write-Log -Level DRY -Message 'Dry run: nothing will be changed.'
    }
    elseif ($opt['NoRestorePoint']) {
        Write-Log -Level WARN -Message 'Skipping the restore point (/norestorepoint). The built-in /undo still works.'
    }
    else {
        Write-Log -Level INFO -Message 'Creating a system restore point...'
        try {
            $sequence = New-TweakRestorePoint
            Write-Log -Level OK -Message ('Restore point ready (sequence number {0}).' -f $sequence)
        }
        catch {
            Write-Log -Level ERROR -Message ('Could not create a restore point: {0}' -f $_.Exception.Message)
            Write-Log -Level ERROR -Message 'No tweaks were applied. Enable System Protection, or explicitly use /norestorepoint.'
            $script:ExitCode = 5
            return
        }
    }

    $steps = New-Object -TypeName 'System.Collections.Generic.List[object]'
    $steps.Add(@{ Name = 'Hardware-accelerated GPU scheduling'; Run = { Invoke-StepGpuScheduling } })
    $steps.Add(@{ Name = 'Multimedia scheduler (network throttling, responsiveness, games task)'; Run = { Invoke-StepMmcss } })
    $steps.Add(@{ Name = 'Network adapter power saving'; Run = { Invoke-StepNicPower } })
    $steps.Add(@{ Name = 'Keep kernel code in RAM'; Run = { Invoke-StepPagingExecutive } })
    $steps.Add(@{ Name = 'Menu show delay'; Run = { Invoke-StepMenuDelay } })
    $steps.Add(@{ Name = 'USB selective suspend'; Run = { Invoke-StepUsbSuspend } })
    if ($opt['Mouse']) { $steps.Add(@{ Name = 'Pointer acceleration'; Run = { Invoke-StepMouse } }) }
    if ($opt['Cpu']) { $steps.Add(@{ Name = 'Minimum processor state'; Run = { Invoke-StepCpuMinState } }) }
    if ($opt['SysMain']) { $steps.Add(@{ Name = 'SysMain (Superfetch)'; Run = { Invoke-StepSysMain } }) }
    if ($opt['Tdr']) { $steps.Add(@{ Name = 'GPU timeout (TDR)'; Run = { Invoke-StepTdr } }) }

    $notSelected = @()
    if (-not $opt['Mouse']) { $notSelected += '/mouse' }
    if (-not $opt['Cpu']) { $notSelected += '/cpu' }
    if (-not $opt['SysMain']) { $notSelected += '/sysmain' }
    if (-not $opt['Tdr']) { $notSelected += '/tdr' }
    if ($notSelected.Count -gt 0) {
        Write-Log -Level INFO -Message ('Optional tweaks not selected: {0} (or /all).' -f ($notSelected -join ' '))
    }

    $index = 0
    foreach ($step in $steps) {
        $index++
        Write-Log -Level INFO -Message ('[{0}/{1}] {2}' -f $index, $steps.Count, $step['Name'])
        try {
            & $step['Run']
        }
        catch {
            Add-Result -Id ([string]$step['Name']) -Description ([string]$step['Name']) -Status Failed -Detail $_.Exception.Message
        }
    }

    try {
        Invoke-PowerApply
    }
    catch {
        Add-Result -Id 'power-apply' -Description 'Re-activate the power scheme' -Status Failed -Detail $_.Exception.Message
    }

    Show-Summary
    $script:ExitCode = if (@($script:Results | Where-Object { $_.Status -eq 'Failed' }).Count -gt 0) { 1 } else { 0 }
}

# OPTWIN_NORUN lets the test suite load the functions above without running them.
if ([string]::IsNullOrEmpty($env:OPTWIN_NORUN)) {
    try {
        Invoke-Main
    }
    catch {
        $script:ExitCode = 1
        Write-Log -Level ERROR -Message ('Unexpected error: {0}' -f $_.Exception.Message)
        Write-Log -Level ERROR -Message ('At: {0}' -f $_.ScriptStackTrace)
    }
    finally {
        if ($script:MutexHeld -and $null -ne $script:Mutex) { $script:Mutex.ReleaseMutex() }
    }
    Wait-ForKey
    [Environment]::Exit([int]$script:ExitCode)
}
