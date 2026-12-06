@echo off
rem Purpose: write one system report next to this script.

setlocal EnableExtensions DisableDelayedExpansion
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" >nul 2>&1
if errorlevel 1 (
    echo ERROR: Could not change to %SystemRoot%\System32.
    exit /b 1
)


if not defined WINDOWSRESCUE_EXTRACT set "WINDOWSRESCUE_EXTRACT="
    set "WR_RAND=%RANDOM%"
    set "WR_PS1=%TEMP%\windowsrescue_sysinfo_%WR_RAND%_%RANDOM%.ps1"
    if defined WINDOWSRESCUE_EXTRACT set "WR_PS1=%WINDOWSRESCUE_EXTRACT%"
call :write_ps1
if errorlevel 1 exit /b 1
if defined WINDOWSRESCUE_EXTRACT exit /b 0
set "STAMP=%RANDOM%%RANDOM%"
for /f "usebackq delims=" %%T in (`"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -Command "Get-Date -Format yyyyMMdd-HHmmss"`) do set "STAMP=%%T"
set "WINDOWSRESCUE_SYSINFO=%~dp0SystemInfo_%STAMP%.txt"

"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "%WR_PS1%"
set "RC=%ERRORLEVEL%"
del /f /q "%WR_PS1%" >nul 2>&1
if errorlevel 1 echo Warning: the previous command failed.
call :pause_end
exit /b %RC%

rem Subroutine :write_ps1.
:write_ps1
(
echo(# Write one system report. The output path comes from WINDOWSRESCUE_SYSINFO.&rem a >
echo($ErrorActionPreference = 'Stop'&rem b >
echo(&rem c >
echo(function Get-MemoryTypeName {&rem d >
echo(    param^([uint16]$SmbiosType^)&rem e >
echo(    $names = @{&rem f >
echo(        20 = 'DDR'&rem g >
echo(        21 = 'DDR2'&rem h >
echo(        22 = 'DDR2 FB-DIMM'&rem i >
echo(        24 = 'DDR3'&rem j >
echo(        26 = 'DDR4'&rem k >
echo(        34 = 'DDR5'&rem l >
echo(    }&rem m >
echo(    if ^($names.ContainsKey^([int]$SmbiosType^)^) {&rem n >
echo(        return $names[[int]$SmbiosType]&rem o >
echo(    }&rem p >
echo(    if ^($SmbiosType -eq 0^) { return 'Unknown' }&rem q >
echo(    return ^('SMBIOS type {0}' -f $SmbiosType^)&rem r >
echo(}&rem s >
echo(&rem t >
echo(function Get-AdapterRamNote {&rem u >
echo(    param^($Bytes^)&rem v >
echo(    if ^($null -eq $Bytes^) { return 'Not available' }&rem w >
echo(    $raw = [uint32]$Bytes&rem x >
echo(    if ^($raw -eq 0^) { return 'Not available' }&rem y >
echo(    $gb = [math]::Round^($raw / 1GB, 2^)&rem z >
echo(    return ^('{0} GB from WMI. This field is 32-bit and cannot represent more than 4 GB.' -f $gb^)&rem aa >
echo(}&rem ab >
echo(&rem ac >
echo(function Add-Line {&rem ad >
echo(    param^([Parameter^(Mandatory^)][string]$Text^)&rem ae >
echo(    $script:Report.Add^($Text^)&rem af >
echo(}&rem ag >
echo(&rem ah >
echo(if ^($MyInvocation.InvocationName -ne '.'^) {&rem ai >
echo(    $target = $env:WINDOWSRESCUE_SYSINFO&rem aj >
echo(    if ^([string]::IsNullOrWhiteSpace^($target^)^) {&rem ak >
echo(        Write-Host 'ERROR: WINDOWSRESCUE_SYSINFO is not set.'&rem al >
echo(        exit 1&rem am >
echo(    }&rem an >
echo(    $script:Report = New-Object System.Collections.Generic.List[string]&rem ao >
echo(    Add-Line '=== System Information Report ==='&rem ap >
echo(    Add-Line ^('Generated: {0}' -f ^(Get-Date -Format 'yyyy-MM-dd HH:mm:ss'^)^)&rem aq >
echo(    Add-Line ''&rem ar >
echo(&rem as >
echo(    $computer = Get-CimInstance -ClassName Win32_ComputerSystem&rem at >
echo(    Add-Line '=== Computer System ==='&rem au >
echo(    Add-Line ^('Manufacturer: {0}' -f $computer.Manufacturer^)&rem av >
echo(    Add-Line ^('Model: {0}' -f $computer.Model^)&rem aw >
echo(    Add-Line ^('System Name: {0}' -f $computer.Name^)&rem ax >
echo(    Add-Line ^('Domain: {0}' -f $computer.Domain^)&rem ay >
echo(    Add-Line ^('Total Physical Memory ^(GB^): {0}' -f ^([math]::Round^($computer.TotalPhysicalMemory / 1GB, 2^)^)^)&rem az >
echo(    Add-Line ''&rem ba >
echo(&rem bb >
echo(    $os = Get-CimInstance -ClassName Win32_OperatingSystem&rem bc >
echo(    Add-Line '=== Operating System ==='&rem bd >
echo(    Add-Line ^('OS Name: {0}' -f $os.Caption^)&rem be >
echo(    Add-Line ^('Version: {0}' -f $os.Version^)&rem bf >
echo(    Add-Line ^('Build Number: {0}' -f $os.BuildNumber^)&rem bg >
echo(    Add-Line ^('Architecture: {0}' -f $os.OSArchitecture^)&rem bh >
echo(    Add-Line ^('Install Date: {0}' -f $os.InstallDate^)&rem bi >
echo(    Add-Line ^('Last Boot Time: {0}' -f $os.LastBootUpTime^)&rem bj >
echo(    Add-Line ''&rem bk >
echo(&rem bl >
echo(    $processors = @^(Get-CimInstance -ClassName Win32_Processor^)&rem bm >
echo(    Add-Line '=== Processor Information ==='&rem bn >
echo(    foreach ^($processor in $processors^) {&rem bo >
echo(        Add-Line ^('CPU: {0}' -f $processor.Name^)&rem bp >
echo(        Add-Line ^('Manufacturer: {0}' -f $processor.Manufacturer^)&rem bq >
echo(        Add-Line ^('Cores: {0}' -f $processor.NumberOfCores^)&rem br >
echo(        Add-Line ^('Logical processors: {0}' -f $processor.NumberOfLogicalProcessors^)&rem bs >
echo(        Add-Line ^('Max clock ^(GHz^): {0}' -f ^([math]::Round^($processor.MaxClockSpeed / 1000, 2^)^)^)&rem bt >
echo(        Add-Line ^('L2 cache ^(KB^): {0}' -f $processor.L2CacheSize^)&rem bu >
echo(        Add-Line ^('L3 cache ^(KB^): {0}' -f $processor.L3CacheSize^)&rem bv >
echo(        Add-Line ''&rem bw >
echo(    }&rem bx >
echo(&rem by >
echo(    Add-Line '=== Memory Information ==='&rem bz >
echo(    foreach ^($module in @^(Get-CimInstance -ClassName Win32_PhysicalMemory^)^) {&rem ca >
echo(        Add-Line 'Memory module:'&rem cb >
echo(        Add-Line ^('  Manufacturer: {0}' -f $module.Manufacturer^)&rem cc >
echo(        Add-Line ^('  Capacity ^(GB^): {0}' -f ^([math]::Round^($module.Capacity / 1GB, 2^)^)^)&rem cd >
echo(        Add-Line ^('  Speed ^(MHz^): {0}' -f $module.Speed^)&rem ce >
echo(        Add-Line ^('  Memory type: {0}' -f ^(Get-MemoryTypeName -SmbiosType ^([uint16]$module.SMBIOSMemoryType^)^)^)&rem cf >
echo(        Add-Line ^('  Bank: {0}' -f $module.BankLabel^)&rem cg >
echo(        Add-Line ''&rem ch >
echo(    }&rem ci >
echo(&rem cj >
echo(    $dxPath = Join-Path $env:TEMP ^('windowsrescue_dxdiag_{0}.txt' -f [guid]::NewGuid^(^).ToString^('N'^)^)&rem ck >
echo(    $dedicated = @^(^)&rem cl >
echo(    try {&rem cm >
echo(        $dxdiag = Join-Path $env:SystemRoot 'System32\dxdiag.exe'&rem cn >
echo(        $process = Start-Process -FilePath $dxdiag -ArgumentList @^('/t', $dxPath^) -Wait -PassThru -WindowStyle Hidden&rem co >
echo(        if ^($process.ExitCode -eq 0 -and ^(Test-Path -LiteralPath $dxPath^)^) {&rem cp >
echo(            $dedicated = @^(Select-String -LiteralPath $dxPath -Pattern 'Dedicated Memory:\s*^(\d+^)\s*MB' -AllMatches ^| ForEach-Object { $_.Matches } ^| ForEach-Object { [int]$_.Groups[1].Value }^)&rem cq >
echo(        }&rem cr >
echo(    }&rem cs >
echo(    catch {&rem ct >
echo(        Add-Line ^('dxdiag was not used: {0}' -f $_.Exception.Message^)&rem cu >
echo(    }&rem cv >
echo(    finally {&rem cw >
echo(        if ^(Test-Path -LiteralPath $dxPath^) {&rem cx >
echo(            Remove-Item -LiteralPath $dxPath -Force -ErrorAction SilentlyContinue&rem cy >
echo(        }&rem cz >
echo(    }&rem da >
echo(&rem db >
echo(    Add-Line '=== Graphics Information ==='&rem dc >
echo(    $gpus = @^(Get-CimInstance -ClassName Win32_VideoController^)&rem dd >
echo(    for ^($i = 0; $i -lt $gpus.Count; $i++^) {&rem de >
echo(        $gpu = $gpus[$i]&rem df >
echo(        Add-Line ^('Graphics card: {0}' -f $gpu.Name^)&rem dg >
echo(        Add-Line ^('  Driver: {0}' -f $gpu.DriverVersion^)&rem dh >
echo(        if ^($i -lt $dedicated.Count^) {&rem di >
echo(            $gb = [math]::Round^($dedicated[$i] / 1024, 2^)&rem dj >
echo(            Add-Line ^('  Dedicated memory ^(GB^): {0} ^(dxdiag^)' -f $gb^)&rem dk >
echo(        }&rem dl >
echo(        else {&rem dm >
echo(            Add-Line ^('  Video memory: {0}' -f ^(Get-AdapterRamNote -Bytes $gpu.AdapterRAM^)^)&rem dn >
echo(        }&rem do >
echo(        Add-Line ^('  Resolution: {0} x {1}' -f $gpu.CurrentHorizontalResolution, $gpu.CurrentVerticalResolution^)&rem dp >
echo(        Add-Line ^('  Refresh ^(Hz^): {0}' -f $gpu.CurrentRefreshRate^)&rem dq >
echo(        Add-Line ''&rem dr >
echo(    }&rem ds >
echo(&rem dt >
echo(    $board = Get-CimInstance -ClassName Win32_BaseBoard&rem du >
echo(    Add-Line '=== Motherboard ==='&rem dv >
echo(    Add-Line ^('Manufacturer: {0}' -f $board.Manufacturer^)&rem dw >
echo(    Add-Line ^('Product: {0}' -f $board.Product^)&rem dx >
echo(    Add-Line ^('Serial: {0}' -f $board.SerialNumber^)&rem dy >
echo(    Add-Line ''&rem dz >
echo(&rem ea >
echo(    $bios = Get-CimInstance -ClassName Win32_BIOS&rem eb >
echo(    Add-Line '=== BIOS ==='&rem ec >
echo(    Add-Line ^('Manufacturer: {0}' -f $bios.Manufacturer^)&rem ed >
echo(    Add-Line ^('Version: {0}' -f $bios.SMBIOSBIOSVersion^)&rem ee >
echo(    Add-Line ^('Release date: {0}' -f $bios.ReleaseDate^)&rem ef >
echo(    Add-Line ''&rem eg >
echo(&rem eh >
echo(    Add-Line '=== Storage ==='&rem ei >
echo(    $physical = @^(^)&rem ej >
echo(    try { $physical = @^(Get-PhysicalDisk -ErrorAction Stop^) } catch { Add-Line ^('Get-PhysicalDisk failed: {0}' -f $_.Exception.Message^) }&rem ek >
echo(    foreach ^($disk in @^(Get-CimInstance -ClassName Win32_DiskDrive^)^) {&rem el >
echo(        $match = $physical ^| Where-Object { $_.DeviceId -eq [string]$disk.Index } ^| Select-Object -First 1&rem em >
echo(        $bus = if ^($match^) { [string]$match.BusType } else { [string]$disk.InterfaceType }&rem en >
echo(        $media = if ^($match^) { [string]$match.MediaType } else { [string]$disk.MediaType }&rem eo >
echo(        Add-Line ^('Disk: {0}' -f $disk.Model^)&rem ep >
echo(        Add-Line ^('  Size ^(GB^): {0}' -f ^([math]::Round^($disk.Size / 1GB, 2^)^)^)&rem eq >
echo(        Add-Line ^('  Bus: {0}' -f $bus^)&rem er >
echo(        Add-Line ^('  Media: {0}' -f $media^)&rem es >
echo(        Add-Line ''&rem et >
echo(    }&rem eu >
echo(&rem ev >
echo(    Add-Line '=== Network adapters ==='&rem ew >
echo(    $adapters = @^(Get-CimInstance -ClassName Win32_NetworkAdapter ^| Where-Object { $_.PhysicalAdapter -eq $true }^)&rem ex >
echo(    foreach ^($adapter in $adapters^) {&rem ey >
echo(        Add-Line ^('Adapter: {0}' -f $adapter.Name^)&rem ez >
echo(        Add-Line ^('  Manufacturer: {0}' -f $adapter.Manufacturer^)&rem fa >
echo(        Add-Line ^('  MAC: {0}' -f $adapter.MACAddress^)&rem fb >
echo(        if ^($adapter.Speed^) { Add-Line ^('  Speed ^(Mbps^): {0}' -f ^([math]::Round^($adapter.Speed / 1000000, 0^)^)^) }&rem fc >
echo(        Add-Line ''&rem fd >
echo(    }&rem fe >
echo(&rem ff >
echo(    $folder = Split-Path -Parent $target&rem fg >
echo(    if ^($folder -and -not ^(Test-Path -LiteralPath $folder^)^) {&rem fh >
echo(        New-Item -ItemType Directory -Path $folder -Force ^| Out-Null&rem fi >
echo(    }&rem fj >
echo(    [IO.File]::WriteAllLines^($target, $script:Report^)&rem fk >
echo(    Write-Host ^('System information written to {0}' -f $target^)&rem fl >
echo(    exit 0&rem fm >
echo(}&rem fn >
) > "%WR_PS1%"
if not exist "%WR_PS1%" (
    echo ERROR: Could not write the helper script.
    exit /b 1
)
exit /b 0

rem Subroutine :pause_end.
:pause_end
timeout /t 10 /nobreak >nul 2>&1
if errorlevel 1 ping -n 11 127.0.0.1 >nul
exit /b 0

