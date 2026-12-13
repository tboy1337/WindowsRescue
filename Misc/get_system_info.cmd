@echo off
rem Purpose: Write a Windows system report.
setlocal EnableExtensions DisableDelayedExpansion
set "ERRORLEVEL="
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" || exit /b 1
if defined WINDOWSRESCUE_EXTRACT goto :extract
set "WR_DIR=%TEMP%\windowsrescue_get_system_info_%RANDOM%_%RANDOM%"
md "%WR_DIR%" || exit /b 1
set "WR_PS1=%WR_DIR%\run.ps1"
call :write_ps1
if errorlevel 1 goto :write_failed
set "STAMP=%RANDOM%_%RANDOM%"
for /f "usebackq delims=" %%T in (`%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe -NoLogo -NoProfile -NonInteractive -Command "[DateTime]::Now.ToString('yyyyMMdd-HHmmss')"`) do set "STAMP=%%T_%RANDOM%_%RANDOM%"
set "REPORT_DIR=%~dp0"
if not defined WINDOWSRESCUE_SYSINFO set "WINDOWSRESCUE_SYSINFO=%REPORT_DIR%SystemInfo_%STAMP%.txt"
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -File "%WR_PS1%"
set "RC=%ERRORLEVEL%"
goto :cleanup

:write_failed
set "RC=1"

:cleanup
if exist "%WR_PS1%" del /q "%WR_PS1%"
rd "%WR_DIR%" || exit /b 1
exit /b %RC%

:extract
rem The extraction gate requires this caller-supplied path.
rem LINT:IGNORE E006
set "WR_PS1=%WINDOWSRESCUE_EXTRACT%"

rem Write the embedded PowerShell script to WR_PS1 and return its write status.
:write_ps1
(
echo(# Write one system report. The output path comes from WINDOWSRESCUE_SYSINFO.
echo($ErrorActionPreference = 'Stop'
echo(
echo(function Get-MemoryTypeName {
echo(    param^([uint16]$SmbiosType^)
echo(    $names = @{
echo(        20 = 'DDR'
echo(        21 = 'DDR2'
echo(        22 = 'DDR2 FB-DIMM'
echo(        24 = 'DDR3'
echo(        26 = 'DDR4'
echo(        34 = 'DDR5'
echo(    }
echo(    if ^($names.ContainsKey^([int]$SmbiosType^)^) {
echo(        return $names[[int]$SmbiosType]
echo(    }
echo(    if ^($SmbiosType -eq 0^) { return 'Unknown' }
echo(    return ^('SMBIOS type {0}' -f $SmbiosType^)
echo(}
echo(
echo(function Get-AdapterRamNote {
echo(    param^($Bytes^)
echo(    if ^($null -eq $Bytes^) { return 'Not available' }
echo(    $raw = [uint32]$Bytes
echo(    if ^($raw -eq 0^) { return 'Not available' }
echo(    $gb = [math]::Round^($raw / 1GB, 2^)
echo(    return ^('{0} GB from WMI. This field is 32-bit and cannot represent more than 4 GB.' -f $gb^)
echo(}
echo(
echo(function Add-Line {
echo(    param^([Parameter^(Mandatory^)][AllowEmptyString^(^)][string]$Text^)
echo(    $script:Report.Add^($Text^)
echo(}
echo(
echo(function Write-SystemReport {
echo(    param^([string]$Target^)
echo(    if ^([string]::IsNullOrWhiteSpace^($target^)^) {
echo(        throw 'WINDOWSRESCUE_SYSINFO is not set.'
echo(    }
echo(    $script:Report = New-Object System.Collections.Generic.List[string]
echo(    Add-Line '=== System Information Report ==='
echo(    Add-Line ^('Generated: {0}' -f ^(Get-Date -Format 'yyyy-MM-dd HH:mm:ss'^)^)
echo(    Add-Line ''
echo(
echo(    $computer = Get-CimInstance -ClassName Win32_ComputerSystem
echo(    Add-Line '=== Computer System ==='
echo(    Add-Line ^('Manufacturer: {0}' -f $computer.Manufacturer^)
echo(    Add-Line ^('Model: {0}' -f $computer.Model^)
echo(    Add-Line ^('Total Physical Memory ^(GB^): {0}' -f ^([math]::Round^($computer.TotalPhysicalMemory / 1GB, 2^)^)^)
echo(    Add-Line ''
echo(
echo(    $os = Get-CimInstance -ClassName Win32_OperatingSystem
echo(    Add-Line '=== Operating System ==='
echo(    Add-Line ^('OS Name: {0}' -f $os.Caption^)
echo(    Add-Line ^('Version: {0}' -f $os.Version^)
echo(    Add-Line ^('Build Number: {0}' -f $os.BuildNumber^)
echo(    Add-Line ^('Architecture: {0}' -f $os.OSArchitecture^)
echo(    Add-Line ^('Install Date: {0}' -f $os.InstallDate^)
echo(    Add-Line ^('Last Boot Time: {0}' -f $os.LastBootUpTime^)
echo(    Add-Line ''
echo(
echo(    $processors = @^(Get-CimInstance -ClassName Win32_Processor^)
echo(    Add-Line '=== Processor Information ==='
echo(    foreach ^($processor in $processors^) {
echo(        Add-Line ^('CPU: {0}' -f $processor.Name^)
echo(        Add-Line ^('Manufacturer: {0}' -f $processor.Manufacturer^)
echo(        Add-Line ^('Cores: {0}' -f $processor.NumberOfCores^)
echo(        Add-Line ^('Logical processors: {0}' -f $processor.NumberOfLogicalProcessors^)
echo(        Add-Line ^('Max clock ^(GHz^): {0}' -f ^([math]::Round^($processor.MaxClockSpeed / 1000, 2^)^)^)
echo(        Add-Line ^('L2 cache ^(KB^): {0}' -f $processor.L2CacheSize^)
echo(        Add-Line ^('L3 cache ^(KB^): {0}' -f $processor.L3CacheSize^)
echo(        Add-Line ''
echo(    }
echo(
echo(    Add-Line '=== Memory Information ==='
echo(    foreach ^($module in @^(Get-CimInstance -ClassName Win32_PhysicalMemory^)^) {
echo(        Add-Line 'Memory module:'
echo(        Add-Line ^('  Manufacturer: {0}' -f $module.Manufacturer^)
echo(        Add-Line ^('  Capacity ^(GB^): {0}' -f ^([math]::Round^($module.Capacity / 1GB, 2^)^)^)
echo(        Add-Line ^('  Speed ^(MHz^): {0}' -f $module.Speed^)
echo(        Add-Line ^('  Memory type: {0}' -f ^(Get-MemoryTypeName -SmbiosType ^([uint16]$module.SMBIOSMemoryType^)^)^)
echo(        Add-Line ^('  Bank: {0}' -f $module.BankLabel^)
echo(        Add-Line ''
echo(    }
echo(
echo(    $dxPath = Join-Path $env:TEMP ^('windowsrescue_dxdiag_{0}.txt' -f [guid]::NewGuid^(^).ToString^('N'^)^)
echo(    $dedicated = @^(^)
echo(    try {
echo(        $dxdiag = Join-Path $env:SystemRoot 'System32\dxdiag.exe'
echo(        $process = Start-Process -FilePath $dxdiag -ArgumentList ^('/t ^"{0}^"' -f $dxPath^) -Wait -PassThru -WindowStyle Hidden
echo(        if ^($process.ExitCode -eq 0 -and ^(Test-Path -LiteralPath $dxPath^)^) {
echo(            $dedicated = @^(Select-String -LiteralPath $dxPath -Pattern 'Dedicated Memory:\s*^(\d+^)\s*MB' -AllMatches ^| ForEach-Object { $_.Matches } ^| ForEach-Object { [int]$_.Groups[1].Value }^)
echo(        }
echo(    }
echo(    catch {
echo(        Add-Line ^('dxdiag was not used: {0}' -f $_.Exception.Message^)
echo(    }
echo(    finally {
echo(        if ^(Test-Path -LiteralPath $dxPath^) {
echo(            Remove-Item -LiteralPath $dxPath -Force -ErrorAction Stop
echo(        }
echo(    }
echo(
echo(    Add-Line '=== Graphics Information ==='
echo(    $gpus = @^(Get-CimInstance -ClassName Win32_VideoController^)
echo(    for ^($i = 0; $i -lt $gpus.Count; $i++^) {
echo(        $gpu = $gpus[$i]
echo(        Add-Line ^('Graphics card: {0}' -f $gpu.Name^)
echo(        Add-Line ^('  Driver: {0}' -f $gpu.DriverVersion^)
echo(        if ^($dedicated.Count -eq 1 -and $gpus.Count -eq 1^) {
echo(            $gb = [math]::Round^($dedicated[$i] / 1024, 2^)
echo(            Add-Line ^('  Dedicated memory ^(GB^): {0} ^(dxdiag^)' -f $gb^)
echo(        }
echo(        else {
echo(            Add-Line ^('  Video memory: {0}' -f ^(Get-AdapterRamNote -Bytes $gpu.AdapterRAM^)^)
echo(        }
echo(        Add-Line ^('  Resolution: {0} x {1}' -f $gpu.CurrentHorizontalResolution, $gpu.CurrentVerticalResolution^)
echo(        Add-Line ^('  Refresh ^(Hz^): {0}' -f $gpu.CurrentRefreshRate^)
echo(        Add-Line ''
echo(    }
echo(
echo(    $board = Get-CimInstance -ClassName Win32_BaseBoard
echo(    Add-Line '=== Motherboard ==='
echo(    Add-Line ^('Manufacturer: {0}' -f $board.Manufacturer^)
echo(    Add-Line ^('Product: {0}' -f $board.Product^)
echo(    Add-Line ''
echo(
echo(    $bios = Get-CimInstance -ClassName Win32_BIOS
echo(    Add-Line '=== BIOS ==='
echo(    Add-Line ^('Manufacturer: {0}' -f $bios.Manufacturer^)
echo(    Add-Line ^('Version: {0}' -f $bios.SMBIOSBIOSVersion^)
echo(    Add-Line ^('Release date: {0}' -f $bios.ReleaseDate^)
echo(    Add-Line ''
echo(
echo(    Add-Line '=== Storage ==='
echo(    $physical = @^(^)
echo(    try { $physical = @^(Get-PhysicalDisk -ErrorAction Stop^) } catch { Add-Line ^('Get-PhysicalDisk failed: {0}' -f $_.Exception.Message^) }
echo(    foreach ^($disk in @^(Get-CimInstance -ClassName Win32_DiskDrive^)^) {
echo(        $match = $physical ^| Where-Object { $_.DeviceId -eq [string]$disk.Index } ^| Select-Object -First 1
echo(        $bus = if ^($match^) { [string]$match.BusType } else { [string]$disk.InterfaceType }
echo(        $media = if ^($match^) { [string]$match.MediaType } else { [string]$disk.MediaType }
echo(        Add-Line ^('Disk: {0}' -f $disk.Model^)
echo(        Add-Line ^('  Size ^(GB^): {0}' -f ^([math]::Round^($disk.Size / 1GB, 2^)^)^)
echo(        Add-Line ^('  Bus: {0}' -f $bus^)
echo(        Add-Line ^('  Media: {0}' -f $media^)
echo(        Add-Line ''
echo(    }
echo(
echo(    Add-Line '=== Network adapters ==='
echo(    $adapters = @^(Get-CimInstance -ClassName Win32_NetworkAdapter ^| Where-Object { $_.PhysicalAdapter -eq $true }^)
echo(    foreach ^($adapter in $adapters^) {
echo(        Add-Line ^('Adapter: {0}' -f $adapter.Name^)
echo(        Add-Line ^('  Manufacturer: {0}' -f $adapter.Manufacturer^)
echo(        if ^($adapter.Speed^) { Add-Line ^('  Speed ^(Mbps^): {0}' -f ^([math]::Round^($adapter.Speed / 1000000, 0^)^)^) }
echo(        Add-Line ''
echo(    }
echo(
echo(    $target = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath^($target^)
echo(    $folder = [IO.Path]::GetDirectoryName^($target^)
echo(    [void][IO.Directory]::CreateDirectory^($folder^)
echo(    $staging = [IO.Path]::Combine^($folder, [guid]::NewGuid^(^).ToString^('N'^) + '.tmp'^)
echo(    $stream = [IO.File]::Open^($staging, 'CreateNew', 'Write', 'None'^)
echo(    try {
echo(        try {
echo(            $writer = [IO.StreamWriter]::new^($stream^)
echo(            try { foreach ^($line in $script:Report^) { $writer.WriteLine^($line^) } }
echo(            finally { $writer.Dispose^(^) }
echo(        } finally { $stream.Dispose^(^) }
echo(        if ^([IO.File]::Exists^($target^)^) {
echo(            # NullString passes a CLR null backup path on Windows PowerShell.
echo(            [IO.File]::Replace^($staging, $target, [NullString]::Value^)
echo(        } else {
echo(            [IO.File]::Move^($staging, $target^)
echo(        }
echo(    }
echo(    finally { [IO.File]::Delete^($staging^) }
echo(    Write-Host ^('System information written to {0}' -f $target^)
echo(}
echo(
echo(if ^($MyInvocation.InvocationName -ne '.'^) {
echo(    Write-SystemReport -Target $env:WINDOWSRESCUE_SYSINFO
echo(}
) > "%WR_PS1%" || exit /b 1
exit /b 0
