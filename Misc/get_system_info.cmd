@echo off
rem Purpose: Write a Windows system report.
setlocal EnableExtensions DisableDelayedExpansion
set "ERRORLEVEL="
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" || exit /b 1
set "WR_SELF=%~f0"
if defined WINDOWSRESCUE_EXTRACT goto :extract
call :resolve_powershell
if errorlevel 1 exit /b 1
call :stage_payload
if errorlevel 1 exit /b 1
call :extract_payload
if errorlevel 1 goto :failed_write
set "STAMP=%RANDOM%_%RANDOM%"
for /f "usebackq delims=" %%T in (`%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe -NoLogo -NoProfile -NonInteractive -Command "[DateTime]::Now.ToString('yyyyMMdd-HHmmss')"`) do set "STAMP=%%T_%RANDOM%_%RANDOM%"
set "REPORT_DIR=%~dp0"
if not defined WINDOWSRESCUE_SYSINFO set "WINDOWSRESCUE_SYSINFO=%REPORT_DIR%SystemInfo_%STAMP%.txt"
"%PSEXE%" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -File "%WR_PS1%"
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
# Write one system report. The output path comes from WINDOWSRESCUE_SYSINFO.
$ErrorActionPreference = 'Stop'

function Get-MemoryTypeName {
    param([uint16]$SmbiosType)
    $names = @{
        20 = 'DDR'
        21 = 'DDR2'
        22 = 'DDR2 FB-DIMM'
        24 = 'DDR3'
        26 = 'DDR4'
        34 = 'DDR5'
    }
    if ($names.ContainsKey([int]$SmbiosType)) {
        return $names[[int]$SmbiosType]
    }
    if ($SmbiosType -eq 0) { return 'Unknown' }
    return ('SMBIOS type {0}' -f $SmbiosType)
}

function Get-AdapterRamNote {
    param($Bytes)
    if ($null -eq $Bytes) { return 'Not available' }
    $raw = [uint32]$Bytes
    if ($raw -eq 0) { return 'Not available' }
    $gb = [math]::Round($raw / 1GB, 2)
    return ('{0} GB from WMI. This field is 32-bit and cannot represent more than 4 GB.' -f $gb)
}

function Add-Line {
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Text)
    $script:Report.Add($Text)
}

function Write-SystemReport {
    param([string]$Target)
    if ([string]::IsNullOrWhiteSpace($target)) {
        throw 'WINDOWSRESCUE_SYSINFO is not set.'
    }
    $script:Report = New-Object System.Collections.Generic.List[string]
    Add-Line '=== System Information Report ==='
    Add-Line ('Generated: {0}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
    Add-Line ''

    $computer = Get-CimInstance -ClassName Win32_ComputerSystem
    Add-Line '=== Computer System ==='
    Add-Line ('Manufacturer: {0}' -f $computer.Manufacturer)
    Add-Line ('Model: {0}' -f $computer.Model)
    Add-Line ('Total Physical Memory (GB): {0}' -f ([math]::Round($computer.TotalPhysicalMemory / 1GB, 2)))
    Add-Line ''

    $os = Get-CimInstance -ClassName Win32_OperatingSystem
    Add-Line '=== Operating System ==='
    Add-Line ('OS Name: {0}' -f $os.Caption)
    Add-Line ('Version: {0}' -f $os.Version)
    Add-Line ('Build Number: {0}' -f $os.BuildNumber)
    Add-Line ('Architecture: {0}' -f $os.OSArchitecture)
    Add-Line ('Install Date: {0}' -f $os.InstallDate)
    Add-Line ('Last Boot Time: {0}' -f $os.LastBootUpTime)
    Add-Line ''

    $processors = @(Get-CimInstance -ClassName Win32_Processor)
    Add-Line '=== Processor Information ==='
    foreach ($processor in $processors) {
        Add-Line ('CPU: {0}' -f $processor.Name)
        Add-Line ('Manufacturer: {0}' -f $processor.Manufacturer)
        Add-Line ('Cores: {0}' -f $processor.NumberOfCores)
        Add-Line ('Logical processors: {0}' -f $processor.NumberOfLogicalProcessors)
        Add-Line ('Max clock (GHz): {0}' -f ([math]::Round($processor.MaxClockSpeed / 1000, 2)))
        Add-Line ('L2 cache (KB): {0}' -f $processor.L2CacheSize)
        Add-Line ('L3 cache (KB): {0}' -f $processor.L3CacheSize)
        Add-Line ''
    }

    Add-Line '=== Memory Information ==='
    foreach ($module in @(Get-CimInstance -ClassName Win32_PhysicalMemory)) {
        Add-Line 'Memory module:'
        Add-Line ('  Manufacturer: {0}' -f $module.Manufacturer)
        Add-Line ('  Capacity (GB): {0}' -f ([math]::Round($module.Capacity / 1GB, 2)))
        Add-Line ('  Speed (MHz): {0}' -f $module.Speed)
        Add-Line ('  Memory type: {0}' -f (Get-MemoryTypeName -SmbiosType ([uint16]$module.SMBIOSMemoryType)))
        Add-Line ('  Bank: {0}' -f $module.BankLabel)
        Add-Line ''
    }

    $dxPath = Join-Path $env:TEMP ('windowsrescue_dxdiag_{0}.txt' -f [guid]::NewGuid().ToString('N'))
    $dedicated = @()
    try {
        $dxdiag = Join-Path $env:SystemRoot 'System32\dxdiag.exe'
        $process = Start-Process -FilePath $dxdiag -ArgumentList ('/t "{0}"' -f $dxPath) -Wait -PassThru -WindowStyle Hidden
        if ($process.ExitCode -eq 0 -and (Test-Path -LiteralPath $dxPath)) {
            $dedicated = @(Select-String -LiteralPath $dxPath -Pattern 'Dedicated Memory:\s*(\d+)\s*MB' -AllMatches | ForEach-Object { $_.Matches } | ForEach-Object { [int]$_.Groups[1].Value })
        }
    }
    catch {
        Add-Line ('dxdiag was not used: {0}' -f $_.Exception.Message)
    }
    finally {
        if (Test-Path -LiteralPath $dxPath) {
            Remove-Item -LiteralPath $dxPath -Force -ErrorAction Stop
        }
    }

    Add-Line '=== Graphics Information ==='
    $gpus = @(Get-CimInstance -ClassName Win32_VideoController)
    for ($i = 0; $i -lt $gpus.Count; $i++) {
        $gpu = $gpus[$i]
        Add-Line ('Graphics card: {0}' -f $gpu.Name)
        Add-Line ('  Driver: {0}' -f $gpu.DriverVersion)
        if ($dedicated.Count -eq 1 -and $gpus.Count -eq 1) {
            $gb = [math]::Round($dedicated[$i] / 1024, 2)
            Add-Line ('  Dedicated memory (GB): {0} (dxdiag)' -f $gb)
        }
        else {
            Add-Line ('  Video memory: {0}' -f (Get-AdapterRamNote -Bytes $gpu.AdapterRAM))
        }
        Add-Line ('  Resolution: {0} x {1}' -f $gpu.CurrentHorizontalResolution, $gpu.CurrentVerticalResolution)
        Add-Line ('  Refresh (Hz): {0}' -f $gpu.CurrentRefreshRate)
        Add-Line ''
    }

    $board = Get-CimInstance -ClassName Win32_BaseBoard
    Add-Line '=== Motherboard ==='
    Add-Line ('Manufacturer: {0}' -f $board.Manufacturer)
    Add-Line ('Product: {0}' -f $board.Product)
    Add-Line ''

    $bios = Get-CimInstance -ClassName Win32_BIOS
    Add-Line '=== BIOS ==='
    Add-Line ('Manufacturer: {0}' -f $bios.Manufacturer)
    Add-Line ('Version: {0}' -f $bios.SMBIOSBIOSVersion)
    Add-Line ('Release date: {0}' -f $bios.ReleaseDate)
    Add-Line ''

    Add-Line '=== Storage ==='
    $physical = @()
    try { $physical = @(Get-PhysicalDisk -ErrorAction Stop) } catch { Add-Line ('Get-PhysicalDisk failed: {0}' -f $_.Exception.Message) }
    foreach ($disk in @(Get-CimInstance -ClassName Win32_DiskDrive)) {
        $match = $physical | Where-Object { $_.DeviceId -eq [string]$disk.Index } | Select-Object -First 1
        $bus = if ($match) { [string]$match.BusType } else { [string]$disk.InterfaceType }
        $media = if ($match) { [string]$match.MediaType } else { [string]$disk.MediaType }
        Add-Line ('Disk: {0}' -f $disk.Model)
        Add-Line ('  Size (GB): {0}' -f ([math]::Round($disk.Size / 1GB, 2)))
        Add-Line ('  Bus: {0}' -f $bus)
        Add-Line ('  Media: {0}' -f $media)
        Add-Line ''
    }

    Add-Line '=== Network adapters ==='
    $adapters = @(Get-CimInstance -ClassName Win32_NetworkAdapter | Where-Object { $_.PhysicalAdapter -eq $true })
    foreach ($adapter in $adapters) {
        Add-Line ('Adapter: {0}' -f $adapter.Name)
        Add-Line ('  Manufacturer: {0}' -f $adapter.Manufacturer)
        if ($adapter.Speed) { Add-Line ('  Speed (Mbps): {0}' -f ([math]::Round($adapter.Speed / 1000000, 0))) }
        Add-Line ''
    }

    $target = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($target)
    $folder = [IO.Path]::GetDirectoryName($target)
    [void][IO.Directory]::CreateDirectory($folder)
    $staging = [IO.Path]::Combine($folder, [guid]::NewGuid().ToString('N') + '.tmp')
    $stream = [IO.File]::Open($staging, 'CreateNew', 'Write', 'None')
    try {
        try {
            $writer = [IO.StreamWriter]::new($stream)
            try { foreach ($line in $script:Report) { $writer.WriteLine($line) } }
            finally { $writer.Dispose() }
        } finally { $stream.Dispose() }
        if ([IO.File]::Exists($target)) {
            # NullString passes a CLR null backup path on Windows PowerShell.
            [IO.File]::Replace($staging, $target, [NullString]::Value)
        } else {
            [IO.File]::Move($staging, $target)
        }
    }
    finally { [IO.File]::Delete($staging) }
    Write-Host ('System information written to {0}' -f $target)
}

if ($MyInvocation.InvocationName -ne '.') {
    Write-SystemReport -Target $env:WINDOWSRESCUE_SYSINFO
}
