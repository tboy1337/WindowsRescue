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

if not defined WINDOWSRESCUE_EXTRACT set "WINDOWSRESCUE_EXTRACT="
    set "WR_RAND=%RANDOM%"
    set "WR_PS1=%TEMP%\windowsrescue_optimize_%WR_RAND%_%RANDOM%.ps1"
    if defined WINDOWSRESCUE_EXTRACT set "WR_PS1=%WINDOWSRESCUE_EXTRACT%"
call :write_ps1
if errorlevel 1 exit /b 1
if defined WINDOWSRESCUE_EXTRACT exit /b 0

"%OPTWIN_PSEXE%" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "%WR_PS1%"
set "RC=%ERRORLEVEL%"
del /f /q "%WR_PS1%" >nul 2>&1
if errorlevel 1 echo Warning: the previous command failed.
exit /b %RC%

rem Subroutine :write_ps1.
:write_ps1
set /a WR_BUILD_2004=19041
set /a WR_VER_2004=2004
set WR_NET_UNLIMITED=4294967295
set /a WR_BUILD_WIN10=10240
set "WR_OPT_NAME=optimize_windows.cmd"
(
echo(Set-StrictMode -Version 2.0&rem a >
echo($ErrorActionPreference = 'Stop'&rem b >
echo(&rem c >
echo(# ----------------------------------------------------------------------------&rem d >
echo(# Constants and script state&rem e >
echo(# ----------------------------------------------------------------------------&rem f >
echo($script:Version = '2.0.0'&rem g >
echo($script:AppDir = Join-Path -Path $env:ProgramData -ChildPath 'WindowsPerformanceTweaks'&rem h >
echo($script:BaselineFile = Join-Path -Path $script:AppDir -ChildPath 'baseline.json'&rem i >
echo($script:RestorePointName = 'Before Windows performance tweaks'&rem j >
echo($script:PowerCfg = Join-Path -Path $env:SystemRoot -ChildPath 'System32\powercfg.exe'&rem k >
echo(&rem l >
echo($script:GuidSubUsb = '2a737441-1930-4402-8d77-b2bebba308a3'&rem m >
echo($script:GuidUsbSelectiveSuspend = '48e6b7a6-50f5-4782-a5d4-53bb8f07e226'&rem n >
echo($script:GuidSubProcessor = '54533251-82be-4824-96c1-47b60b740d00'&rem o >
echo($script:GuidProcThrottleMin = '893dee8e-2bef-41e0-89c6-b55d0929964c'&rem p >
echo(&rem q >
echo($script:LogFile = $null&rem r >
echo($script:Results = New-Object -TypeName 'System.Collections.Generic.List[object]'&rem s >
echo($script:Baseline = New-Object -TypeName 'System.Collections.Generic.List[object]'&rem t >
echo($script:PowerSchemesToApply = @{}&rem u >
echo($script:NeedsRestart = $false&rem v >
echo($script:NeedsSignOut = $false&rem w >
echo($script:SkipPause = $false&rem x >
echo($script:OsBuild = 0&rem y >
echo($script:RamGb = 0.0&rem z >
echo($script:IsPortable = $false&rem aa >
echo($script:Mutex = $null&rem ab >
echo($script:MutexHeld = $false&rem ac >
echo($script:ExitCode = 1&rem ad >
echo($script:Opt = $null&rem ae >
echo(&rem af >
echo(# ----------------------------------------------------------------------------&rem ag >
echo(# Logging and result tracking&rem ah >
echo(# ----------------------------------------------------------------------------&rem ai >
echo(function Write-Log {&rem aj >
echo(    [CmdletBinding^(^)]&rem ak >
echo(    param^(&rem al >
echo(        [Parameter^(Mandatory^)][ValidateSet^('INFO', 'OK', 'SKIP', 'WARN', 'ERROR', 'DRY'^)][string]$Level,&rem am >
echo(        [Parameter^(Mandatory^)][string]$Message&rem an >
echo(    ^)&rem ao >
echo(    $stamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'&rem ap >
echo(    $color = switch ^($Level^) {&rem aq >
echo(        'OK' { 'Green' }&rem ar >
echo(        'WARN' { 'Yellow' }&rem as >
echo(        'ERROR' { 'Red' }&rem at >
echo(        'DRY' { 'Cyan' }&rem au >
echo(        'SKIP' { 'DarkGray' }&rem av >
echo(        default { 'Gray' }&rem aw >
echo(    }&rem ax >
echo(    Write-Host ^('[{0,-5}] {1}' -f $Level, $Message^) -ForegroundColor $color&rem ay >
echo(    if ^($null -ne $script:LogFile^) {&rem az >
echo(        try {&rem ba >
echo(            Add-Content -LiteralPath $script:LogFile -Value ^('{0} [{1,-5}] {2}' -f $stamp, $Level, $Message^) -Encoding UTF8&rem bb >
echo(        }&rem bc >
echo(        catch {&rem bd >
echo(            $script:LogFile = $null&rem be >
echo(            Write-Host ^('[WARN ] Writing to the log file failed and file logging was turned off: {0}' -f $_.Exception.Message^) -ForegroundColor Yellow&rem bf >
echo(        }&rem bg >
echo(    }&rem bh >
echo(}&rem bi >
echo(&rem bj >
echo(function Add-Result {&rem bk >
echo(    [CmdletBinding^(^)]&rem bl >
echo(    param^(&rem bm >
echo(        [Parameter^(Mandatory^)][string]$Id,&rem bn >
echo(        [Parameter^(Mandatory^)][string]$Description,&rem bo >
echo(        [Parameter^(Mandatory^)][ValidateSet^('Applied', 'Skipped', 'Failed', 'DryRun', 'Restored'^)][string]$Status,&rem bp >
echo(        [string]$Detail = ''&rem bq >
echo(    ^)&rem br >
echo(    $script:Results.Add^([pscustomobject]@{ Id = $Id; Description = $Description; Status = $Status; Detail = $Detail }^)&rem bs >
echo(    $level = switch ^($Status^) {&rem bt >
echo(        'Applied' { 'OK' }&rem bu >
echo(        'Restored' { 'OK' }&rem bv >
echo(        'Skipped' { 'SKIP' }&rem bw >
echo(        'DryRun' { 'DRY' }&rem bx >
echo(        default { 'ERROR' }&rem by >
echo(    }&rem bz >
echo(    $text = if ^($Detail^) { '{0} - {1}' -f $Description, $Detail } else { $Description }&rem ca >
echo(    Write-Log -Level $level -Message ^('{0}: {1}' -f $Status.ToUpperInvariant^(^), $text^)&rem cb >
echo(}&rem cc >
echo(&rem cd >
echo(# ----------------------------------------------------------------------------&rem ce >
echo(# Option parsing&rem cf >
echo(# ----------------------------------------------------------------------------&rem cg >
echo(function ConvertFrom-ArgumentString {&rem ch >
echo(    [CmdletBinding^(^)]&rem ci >
echo(    param^([AllowEmptyString^(^)][AllowNull^(^)][string]$Text^)&rem cj >
echo(    $opt = @{&rem ck >
echo(        Undo = $false; DryRun = $false; NoRestorePoint = $false; NoPause = $false; NoElevate = $false&rem cl >
echo(        Help = $false; Mouse = $false; Tdr = $false; SysMain = $false; Cpu = $false; Unknown = @^(^)&rem cm >
echo(    }&rem cn >
echo(    if ^([string]::IsNullOrWhiteSpace^($Text^)^) { return $opt }&rem co >
echo(    foreach ^($token in ^($Text -split '\s+'^)^) {&rem cp >
echo(        if ^([string]::IsNullOrEmpty^($token^)^) { continue }&rem cq >
echo(        switch ^($token.TrimStart^([char[]]'/-'^).ToLowerInvariant^(^)^) {&rem cr >
echo(            'undo' { $opt['Undo'] = $true }&rem cs >
echo(            'dryrun' { $opt['DryRun'] = $true }&rem ct >
echo(            'norestorepoint' { $opt['NoRestorePoint'] = $true }&rem cu >
echo(            'nopause' { $opt['NoPause'] = $true }&rem cv >
echo(            'noelevate' { $opt['NoElevate'] = $true }&rem cw >
echo(            'mouse' { $opt['Mouse'] = $true }&rem cx >
echo(            'cpu' { $opt['Cpu'] = $true }&rem cy >
echo(            'sysmain' { $opt['SysMain'] = $true }&rem cz >
echo(            'tdr' { $opt['Tdr'] = $true }&rem da >
echo(            'all' { $opt['Mouse'] = $true; $opt['Cpu'] = $true; $opt['SysMain'] = $true; $opt['Tdr'] = $true }&rem db >
echo(            { $_ -in @^('help', 'h', '?'^) } { $opt['Help'] = $true }&rem dc >
echo(            default { $opt['Unknown'] += $token }&rem dd >
echo(        }&rem de >
echo(    }&rem df >
echo(    return $opt&rem dg >
echo(}&rem dh >
echo(&rem di >
echo(function Show-Usage {&rem dj >
echo(    [CmdletBinding^(^)]&rem dk >
echo(    param^(^)&rem dl >
echo(    $lines = @^(&rem dm >
echo(        ^('Windows performance tweaks {0}' -f $script:Version^),&rem dn >
echo(        '',&rem do >
echo(        'Usage: %WR_OPT_NAME% [options]',&rem dp >
echo(        '  ^(no options^)      Apply the recommended tweaks.',&rem dq >
echo(        '  /undo             Restore every value recorded by earlier runs.',&rem dr >
echo(        '  /dryrun           Show what would change; write nothing.',&rem ds >
echo(        '  /norestorepoint   Skip the system restore point ^(built-in /undo still works^).',&rem dt >
echo(        '  /nopause          Do not wait for a key press at the end.',&rem du >
echo(        '  /noelevate        Fail instead of asking for administrator rights.',&rem dv >
echo(        '  /mouse            Also disable pointer acceleration.',&rem dw >
echo(        '  /cpu              Also set the minimum processor state to 100 percent on AC.',&rem dx >
echo(        '  /sysmain          Also disable SysMain ^(Superfetch^) on SSD systems.',&rem dy >
echo(        '  /tdr              Also raise the GPU timeout ^(TDR^) delays.',&rem dz >
echo(        '  /all              Same as /mouse /cpu /sysmain /tdr.',&rem ea >
echo(        '  /help             Show this help.'&rem eb >
echo(    ^)&rem ec >
echo(    foreach ^($line in $lines^) { Write-Host $line }&rem ed >
echo(}&rem ee >
echo(&rem ef >
echo(# ----------------------------------------------------------------------------&rem eg >
echo(# Environment helpers&rem eh >
echo(# ----------------------------------------------------------------------------&rem ei >
echo(&rem ej >
echo(function Set-AdminOnlyDirectory {&rem ek >
echo(    [CmdletBinding^(^)]&rem el >
echo(    param^([Parameter^(Mandatory^)][string]$Path^)&rem em >
echo(    $acl = New-Object System.Security.AccessControl.DirectorySecurity&rem en >
echo(    $acl.SetAccessRuleProtection^($true, $false^)&rem eo >
echo(    $inherit = [System.Security.AccessControl.InheritanceFlags]'ContainerInherit,ObjectInherit'&rem ep >
echo(    $none = [System.Security.AccessControl.PropagationFlags]::None&rem eq >
echo(    $allow = [System.Security.AccessControl.AccessControlType]::Allow&rem er >
echo(    $rights = [System.Security.AccessControl.FileSystemRights]::FullControl&rem es >
echo(    foreach ^($sid in @^('S-1-5-18', 'S-1-5-32-544'^)^) {&rem et >
echo(        $id = New-Object System.Security.Principal.SecurityIdentifier $sid&rem eu >
echo(        $rule = New-Object System.Security.AccessControl.FileSystemAccessRule^($id, $rights, $inherit, $none, $allow^)&rem ev >
echo(        $acl.AddAccessRule^($rule^)&rem ew >
echo(    }&rem ex >
echo(    Set-Acl -LiteralPath $Path -AclObject $acl&rem ey >
echo(}&rem ez >
echo(&rem fa >
echo(function Test-Elevated {&rem fb >
echo(    [CmdletBinding^(^)]&rem fc >
echo(    param^(^)&rem fd >
echo(    $identity = [Security.Principal.WindowsIdentity]::GetCurrent^(^)&rem fe >
echo(    $principal = New-Object -TypeName Security.Principal.WindowsPrincipal -ArgumentList $identity&rem ff >
echo(    return $principal.IsInRole^([Security.Principal.WindowsBuiltInRole]::Administrator^)&rem fg >
echo(}&rem fh >
echo(&rem fi >
echo(function Invoke-Native {&rem fj >
echo(    [CmdletBinding^(^)]&rem fk >
echo(    param^(&rem fl >
echo(        [Parameter^(Mandatory^)][string]$FilePath,&rem fm >
echo(        [Parameter^(Mandatory^)][string[]]$Arguments&rem fn >
echo(    ^)&rem fo >
echo(    $previous = $ErrorActionPreference&rem fp >
echo(    $ErrorActionPreference = 'Continue'&rem fq >
echo(    try {&rem fr >
echo(        $lines = @^(^& $FilePath @Arguments 2^>^&1 ^| ForEach-Object { [string]$_ }^)
echo(        $code = $LASTEXITCODE&rem fs >
echo(    }&rem ft >
echo(    finally {&rem fu >
echo(        $ErrorActionPreference = $previous&rem fv >
echo(    }&rem fw >
echo(    return [pscustomobject]@{ ExitCode = $code; Output = ^($lines -join [Environment]::NewLine^) }&rem fx >
echo(}&rem fy >
echo(&rem fz >
echo(function Test-PortableComputer {&rem ga >
echo(    [CmdletBinding^(^)]&rem gb >
echo(    param^(^)&rem gc >
echo(    $portableTypes = @^(8, 9, 10, 11, 12, 14, 18, 21, 30, 31, 32^)&rem gd >
echo(    $desktopTypes = @^(3, 4, 5, 6, 7, 13, 15, 16, 17, 23, 24, 35, 36^)&rem ge >
echo(    $types = @^(^)&rem gf >
echo(    try {&rem gg >
echo(        $types = @^(^(Get-CimInstance -ClassName Win32_SystemEnclosure -ErrorAction Stop^).ChassisTypes^)&rem gh >
echo(    }&rem gi >
echo(    catch {&rem gj >
echo(        Write-Log -Level WARN -Message ^('Could not read the chassis type: {0}' -f $_.Exception.Message^)&rem gk >
echo(    }&rem gl >
echo(    foreach ^($type in $types^) {&rem gm >
echo(        if ^($portableTypes -contains [int]$type^) { return $true }&rem gn >
echo(    }&rem go >
echo(    foreach ^($type in $types^) {&rem gp >
echo(        if ^($desktopTypes -contains [int]$type^) { return $false }&rem gq >
echo(    }&rem gr >
echo(    $battery = @^(Get-CimInstance -ClassName Win32_Battery -ErrorAction SilentlyContinue^)&rem gs >
echo(    return ^($battery.Count -gt 0^)&rem gt >
echo(}&rem gu >
echo(&rem gv >
echo(function Get-SystemDriveMediaType {&rem gw >
echo(    [CmdletBinding^(^)]&rem gx >
echo(    param^(^)&rem gy >
echo(    $letter = $env:SystemDrive.TrimEnd^(':'^)&rem gz >
echo(    try {&rem ha >
echo(        $partition = Get-Partition -DriveLetter $letter -ErrorAction Stop&rem hb >
echo(        $disk = Get-Disk -Number $partition.DiskNumber -ErrorAction Stop&rem hc >
echo(        $physical = Get-PhysicalDisk -ErrorAction Stop ^| Where-Object { [string]$_.DeviceId -eq [string]$disk.Number } ^| Select-Object -First 1&rem hd >
echo(        if ^($null -eq $physical^) { return 'Unknown' }&rem he >
echo(        return [string]$physical.MediaType&rem hf >
echo(    }&rem hg >
echo(    catch {&rem hh >
echo(        Write-Log -Level WARN -Message ^('Could not determine the system drive media type: {0}' -f $_.Exception.Message^)&rem hi >
echo(        return 'Unknown'&rem hj >
echo(    }&rem hk >
echo(}&rem hl >
echo(&rem hm >
echo(function Get-TargetUserSid {&rem hn >
echo(    [CmdletBinding^(^)]&rem ho >
echo(    param^(^)&rem hp >
echo(    $current = [Security.Principal.WindowsIdentity]::GetCurrent^(^).User.Value&rem hq >
echo(    try {&rem hr >
echo(        $userName = ^(Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop^).UserName&rem hs >
echo(        if ^(-not [string]::IsNullOrEmpty^($userName^)^) {&rem ht >
echo(            $account = New-Object -TypeName Security.Principal.NTAccount -ArgumentList $userName&rem hu >
echo(            $sid = $account.Translate^([Security.Principal.SecurityIdentifier]^).Value&rem hv >
echo(            $base = Open-RegistryBase -Hive 'Users'&rem hw >
echo(            try {&rem hx >
echo(                $root = $base.OpenSubKey^($sid, $false^)&rem hy >
echo(                if ^($null -ne $root^) {&rem hz >
echo(                    $root.Close^(^)&rem ia >
echo(                    return $sid&rem ib >
echo(                }&rem ic >
echo(            }&rem id >
echo(            finally {&rem ie >
echo(                $base.Close^(^)&rem if >
echo(            }&rem ig >
echo(        }&rem ih >
echo(    }&rem ii >
echo(    catch {&rem ij >
echo(        Write-Log -Level WARN -Message ^('Could not resolve the signed-in user, using the current account: {0}' -f $_.Exception.Message^)&rem ik >
echo(    }&rem il >
echo(    return $current&rem im >
echo(}&rem in >
echo(&rem io >
echo(# ----------------------------------------------------------------------------&rem ip >
echo(# Registry primitives ^(always the 64-bit view, independent of host bitness^)&rem iq >
echo(# ----------------------------------------------------------------------------&rem ir >
echo(function Open-RegistryBase {&rem is >
echo(    [CmdletBinding^(^)]&rem it >
echo(    param^([Parameter^(Mandatory^)][ValidateSet^('LocalMachine', 'Users'^)][string]$Hive^)&rem iu >
echo(    $hiveEnum = if ^($Hive -eq 'Users'^) { [Microsoft.Win32.RegistryHive]::Users } else { [Microsoft.Win32.RegistryHive]::LocalMachine }&rem iv >
echo(    return [Microsoft.Win32.RegistryKey]::OpenBaseKey^($hiveEnum, [Microsoft.Win32.RegistryView]::Registry64^)&rem iw >
echo(}&rem ix >
echo(&rem iy >
echo(function Assert-HiveRoot {&rem iz >
echo(    [CmdletBinding^(^)]&rem ja >
echo(    param^([string]$Hive, [string]$SubKey^)&rem jb >
echo(    if ^($Hive -ne 'Users'^) { return }&rem jc >
echo(    $sid = $SubKey.Split^('\'^)[0]&rem jd >
echo(    $base = Open-RegistryBase -Hive 'Users'&rem je >
echo(    try {&rem jf >
echo(        $root = $base.OpenSubKey^($sid, $false^)&rem jg >
echo(        if ^($null -eq $root^) { throw ^('The user registry hive for {0} is not loaded.' -f $sid^) }&rem jh >
echo(        $root.Close^(^)&rem ji >
echo(    }&rem jj >
echo(    finally {&rem jk >
echo(        $base.Close^(^)&rem jl >
echo(    }&rem jm >
echo(}&rem jn >
echo(&rem jo >
echo(function Get-RegistryValueState {&rem jp >
echo(    [CmdletBinding^(^)]&rem jq >
echo(    param^([string]$Hive, [string]$SubKey, [string]$Name^)&rem jr >
echo(    $base = Open-RegistryBase -Hive $Hive&rem js >
echo(    try {&rem jt >
echo(        $key = $base.OpenSubKey^($SubKey, $false^)&rem ju >
echo(        if ^($null -eq $key^) {&rem jv >
echo(            return [pscustomobject]@{ KeyExists = $false; Existed = $false; Kind = ''; Value = $null }&rem jw >
echo(        }&rem jx >
echo(        try {&rem jy >
echo(            if ^(@^($key.GetValueNames^(^)^) -notcontains $Name^) {&rem jz >
echo(                return [pscustomobject]@{ KeyExists = $true; Existed = $false; Kind = ''; Value = $null }&rem ka >
echo(            }&rem kb >
echo(            $kind = $key.GetValueKind^($Name^)&rem kc >
echo(            $value = $key.GetValue^($Name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames^)&rem kd >
echo(            return [pscustomobject]@{ KeyExists = $true; Existed = $true; Kind = $kind.ToString^(^); Value = $value }&rem ke >
echo(        }&rem kf >
echo(        finally {&rem kg >
echo(            $key.Close^(^)&rem kh >
echo(        }&rem ki >
echo(    }&rem kj >
echo(    finally {&rem kk >
echo(        $base.Close^(^)&rem kl >
echo(    }&rem km >
echo(}&rem kn >
echo(&rem ko >
echo(function Set-RegistryValueRaw {&rem kp >
echo(    [CmdletBinding^(^)]&rem kq >
echo(    param^(&rem kr >
echo(        [string]$Hive,&rem ks >
echo(        [string]$SubKey,&rem kt >
echo(        [string]$Name,&rem ku >
echo(        [Microsoft.Win32.RegistryValueKind]$Kind,&rem kv >
echo(        $Value&rem kw >
echo(    ^)&rem kx >
echo(    Assert-HiveRoot -Hive $Hive -SubKey $SubKey&rem ky >
echo(    $base = Open-RegistryBase -Hive $Hive&rem kz >
echo(    try {&rem la >
echo(        $key = $base.CreateSubKey^($SubKey^)&rem lb >
echo(        try {&rem lc >
echo(            $key.SetValue^($Name, $Value, $Kind^)&rem ld >
echo(        }&rem le >
echo(        finally {&rem lf >
echo(            $key.Close^(^)&rem lg >
echo(        }&rem lh >
echo(    }&rem li >
echo(    finally {&rem lj >
echo(        $base.Close^(^)&rem lk >
echo(    }&rem ll >
echo(}&rem lm >
echo(&rem ln >
echo(function Remove-RegistryValueRaw {&rem lo >
echo(    [CmdletBinding^(^)]&rem lp >
echo(    param^([string]$Hive, [string]$SubKey, [string]$Name^)&rem lq >
echo(    Assert-HiveRoot -Hive $Hive -SubKey $SubKey&rem lr >
echo(    $base = Open-RegistryBase -Hive $Hive&rem ls >
echo(    try {&rem lt >
echo(        $key = $base.OpenSubKey^($SubKey, $true^)&rem lu >
echo(        if ^($null -ne $key^) {&rem lv >
echo(            try {&rem lw >
echo(                $key.DeleteValue^($Name, $false^)&rem lx >
echo(            }&rem ly >
echo(            finally {&rem lz >
echo(                $key.Close^(^)&rem ma >
echo(            }&rem mb >
echo(        }&rem mc >
echo(    }&rem md >
echo(    finally {&rem me >
echo(        $base.Close^(^)&rem mf >
echo(    }&rem mg >
echo(}&rem mh >
echo(&rem mi >
echo(function ConvertTo-DWordInt32 {&rem mj >
echo(    [CmdletBinding^(^)]&rem mk >
echo(    param^([Parameter^(Mandatory^)][long]$Value^)&rem ml >
echo(    if ^($Value -lt [int]::MinValue -or $Value -gt [uint32]::MaxValue^) {&rem mm >
echo(        throw ^('Value {0} is outside the DWORD range.' -f $Value^)&rem mn >
echo(    }&rem mo >
echo(    if ^($Value -gt [int]::MaxValue^) { return [int]^($Value - 4294967296^) }&rem mp >
echo(    return [int]$Value&rem mq >
echo(}&rem mr >
echo(&rem ms >
echo(# ----------------------------------------------------------------------------&rem mt >
echo(# Baseline ^(original values^) used by /undo&rem mu >
echo(# ----------------------------------------------------------------------------&rem mv >
echo(function Import-Baseline {&rem mw >
echo(    [CmdletBinding^(^)]&rem mx >
echo(    param^(^)&rem my >
echo(    $script:Baseline = New-Object -TypeName 'System.Collections.Generic.List[object]'&rem mz >
echo(    if ^(-not ^(Test-Path -LiteralPath $script:BaselineFile^)^) { return }&rem na >
echo(    try {&rem nb >
echo(        $document = [IO.File]::ReadAllText^($script:BaselineFile^) ^| ConvertFrom-Json&rem nc >
echo(        foreach ^($item in @^($document.Items^)^) { $script:Baseline.Add^($item^) }&rem nd >
echo(    }&rem ne >
echo(    catch {&rem nf >
echo(        throw ^('The baseline file {0} is unreadable ^({1}^). It was left untouched; repair or move it before running again.' -f $script:BaselineFile, $_.Exception.Message^)&rem ng >
echo(    }&rem nh >
echo(}&rem ni >
echo(&rem nj >
echo(function Save-Baseline {&rem nk >
echo(    [CmdletBinding^(^)]&rem nl >
echo(    param^(^)&rem nm >
echo(    # @^(^) on a generic List throws under Set-StrictMode 2 in Windows PowerShell 5.1.&rem nn >
echo(    $items = @^(foreach ^($item in $script:Baseline^) { $item }^)&rem no >
echo(    $document = [ordered]@{&rem np >
echo(        Version  = 1&rem nq >
echo(        Updated  = ^(Get-Date^).ToString^('o'^)&rem nr >
echo(        Computer = $env:COMPUTERNAME&rem ns >
echo(        Items    = $items&rem nt >
echo(    }&rem nu >
echo(    $json = ConvertTo-Json -InputObject $document -Depth 6&rem nv >
echo(    $temporary = $script:BaselineFile + '.tmp'&rem nw >
echo(    [IO.File]::WriteAllText^($temporary, $json, ^(New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $false^)^)&rem nx >
echo(    Move-Item -LiteralPath $temporary -Destination $script:BaselineFile -Force&rem ny >
echo(}&rem nz >
echo(&rem oa >
echo(function Add-Baseline {&rem ob >
echo(    [CmdletBinding^(^)]&rem oc >
echo(    param^([Parameter^(Mandatory^)][hashtable]$Entry^)&rem od >
echo(    foreach ^($existing in $script:Baseline^) {&rem oe >
echo(        if ^($existing.Key -eq $Entry['Key']^) { return }&rem of >
echo(    }&rem og >
echo(    $script:Baseline.Add^([pscustomobject]$Entry^)&rem oh >
echo(    Save-Baseline&rem oi >
echo(}&rem oj >
echo(&rem ok >
echo(# ----------------------------------------------------------------------------&rem ol >
echo(# Tweak primitives&rem om >
echo(# ----------------------------------------------------------------------------&rem on >
echo(function Set-TweakRegistry {&rem oo >
echo(    [CmdletBinding^(^)]&rem op >
echo(    param^(&rem oq >
echo(        [Parameter^(Mandatory^)][string]$Id,&rem or >
echo(        [Parameter^(Mandatory^)][string]$Description,&rem os >
echo(        [Parameter^(Mandatory^)][ValidateSet^('LocalMachine', 'Users'^)][string]$Hive,&rem ot >
echo(        [Parameter^(Mandatory^)][string]$SubKey,&rem ou >
echo(        [Parameter^(Mandatory^)][string]$Name,&rem ov >
echo(        [Parameter^(Mandatory^)][Microsoft.Win32.RegistryValueKind]$Kind,&rem ow >
echo(        [Parameter^(Mandatory^)]$Value,&rem ox >
echo(        [switch]$RequireKey&rem oy >
echo(    ^)&rem oz >
echo(    try {&rem pa >
echo(        $desired = if ^($Kind -eq [Microsoft.Win32.RegistryValueKind]::DWord^) { ConvertTo-DWordInt32 -Value $Value } else { [string]$Value }&rem pb >
echo(        $current = Get-RegistryValueState -Hive $Hive -SubKey $SubKey -Name $Name&rem pc >
echo(        if ^($RequireKey -and -not $current.KeyExists^) {&rem pd >
echo(            Add-Result -Id $Id -Description $Description -Status Skipped -Detail 'registry key is not present on this system'&rem pe >
echo(            return&rem pf >
echo(        }&rem pg >
echo(        if ^($current.Existed -and $current.Kind -eq $Kind.ToString^(^) -and ^([string]$current.Value^) -eq ^([string]$desired^)^) {&rem ph >
echo(            Add-Result -Id $Id -Description $Description -Status Skipped -Detail 'already set'&rem pi >
echo(            return&rem pj >
echo(        }&rem pk >
echo(        if ^($script:Opt['DryRun']^) {&rem pl >
echo(            Add-Result -Id $Id -Description $Description -Status DryRun -Detail ^('would set {0} to {1}' -f $Name, $desired^)&rem pm >
echo(            return&rem pn >
echo(        }&rem po >
echo(        Add-Baseline -Entry @{&rem pp >
echo(            Key = ^('Reg^|{0}^|{1}^|{2}' -f $Hive, $SubKey, $Name^); Type = 'Registry'; Hive = $Hive; SubKey = $SubKey&rem pq >
echo(            Name = $Name; Existed = [bool]$current.Existed; Kind = [string]$current.Kind; Value = $current.Value&rem pr >
echo(        }&rem ps >
echo(        Set-RegistryValueRaw -Hive $Hive -SubKey $SubKey -Name $Name -Kind $Kind -Value $desired&rem pt >
echo(        $after = Get-RegistryValueState -Hive $Hive -SubKey $SubKey -Name $Name&rem pu >
echo(        if ^(-not $after.Existed -or ^([string]$after.Value^) -ne ^([string]$desired^)^) {&rem pv >
echo(            throw ^('read-back after writing returned {0}' -f $after.Value^)&rem pw >
echo(        }&rem px >
echo(        Add-Result -Id $Id -Description $Description -Status Applied -Detail ^('{0} = {1}' -f $Name, $desired^)&rem py >
echo(    }&rem pz >
echo(    catch {&rem qa >
echo(        Add-Result -Id $Id -Description $Description -Status Failed -Detail $_.Exception.Message&rem qb >
echo(    }&rem qc >
echo(}&rem qd >
echo(&rem qe >
echo(function Get-ActiveSchemeGuid {&rem qf >
echo(    [CmdletBinding^(^)]&rem qg >
echo(    param^(^)&rem qh >
echo(    $result = Invoke-Native -FilePath $script:PowerCfg -Arguments @^('/getactivescheme'^)&rem qi >
echo(    if ^($result.ExitCode -ne 0^) {&rem qj >
echo(        throw ^('powercfg /getactivescheme failed ^(exit {0}^): {1}' -f $result.ExitCode, $result.Output^)&rem qk >
echo(    }&rem ql >
echo(    $match = [regex]::Match^($result.Output, '[0-9a-fA-F]{8}-^(?:[0-9a-fA-F]{4}-^){3}[0-9a-fA-F]{12}'^)&rem qm >
echo(    if ^(-not $match.Success^) { throw ^('Could not find the active power scheme GUID in: {0}' -f $result.Output^) }&rem qn >
echo(    return $match.Value.ToLowerInvariant^(^)&rem qo >
echo(}&rem qp >
echo(&rem qq >
echo(function Get-PowerSettingIndex {&rem qr >
echo(    [CmdletBinding^(^)]&rem qs >
echo(    param^([string]$Scheme, [string]$SubGroup, [string]$Setting^)&rem qt >
echo(    $result = Invoke-Native -FilePath $script:PowerCfg -Arguments @^('/query', $Scheme, $SubGroup, $Setting^)&rem qu >
echo(    if ^($result.ExitCode -ne 0^) { return $null }&rem qv >
echo(    # The last two hex numbers are the current AC and DC indexes; this avoids parsing localized labels.&rem qw >
echo(    $hex = @^([regex]::Matches^($result.Output, '0x[0-9a-fA-F]+'^)^)&rem qx >
echo(    if ^($hex.Count -lt 2^) { return $null }&rem qy >
echo(    return [pscustomobject]@{&rem qz >
echo(        AC = [Convert]::ToInt32^($hex[$hex.Count - 2].Value.Substring^(2^), 16^)&rem ra >
echo(        DC = [Convert]::ToInt32^($hex[$hex.Count - 1].Value.Substring^(2^), 16^)&rem rb >
echo(    }&rem rc >
echo(}&rem rd >
echo(&rem re >
echo(function Set-PowerValue {&rem rf >
echo(    [CmdletBinding^(^)]&rem rg >
echo(    param^(&rem rh >
echo(        [string]$Scheme,&rem ri >
echo(        [string]$SubGroup,&rem rj >
echo(        [string]$Setting,&rem rk >
echo(        [Parameter^(Mandatory^)][ValidateSet^('AC', 'DC'^)][string]$Mode,&rem rl >
echo(        [int]$Value&rem rm >
echo(    ^)&rem rn >
echo(    $verb = if ^($Mode -eq 'AC'^) { '/setacvalueindex' } else { '/setdcvalueindex' }&rem ro >
echo(    $result = Invoke-Native -FilePath $script:PowerCfg -Arguments @^($verb, $Scheme, $SubGroup, $Setting, [string]$Value^)&rem rp >
echo(    if ^($result.ExitCode -ne 0^) {&rem rq >
echo(        throw ^('powercfg {0} failed ^(exit {1}^): {2}' -f $verb, $result.ExitCode, $result.Output.Trim^(^)^)&rem rr >
echo(    }&rem rs >
echo(}&rem rt >
echo(&rem ru >
echo(function Set-TweakPower {&rem rv >
echo(    [CmdletBinding^(^)]&rem rw >
echo(    param^(&rem rx >
echo(        [Parameter^(Mandatory^)][string]$Id,&rem ry >
echo(        [Parameter^(Mandatory^)][string]$Description,&rem rz >
echo(        [Parameter^(Mandatory^)][string]$SubGroup,&rem sa >
echo(        [Parameter^(Mandatory^)][string]$Setting,&rem sb >
echo(        [Parameter^(Mandatory^)][string[]]$Modes,&rem sc >
echo(        [Parameter^(Mandatory^)][int]$Value&rem sd >
echo(    ^)&rem se >
echo(    try {&rem sf >
echo(        $scheme = Get-ActiveSchemeGuid&rem sg >
echo(        $current = Get-PowerSettingIndex -Scheme $scheme -SubGroup $SubGroup -Setting $Setting&rem sh >
echo(        if ^($null -eq $current^) {&rem si >
echo(            Add-Result -Id $Id -Description $Description -Status Skipped -Detail 'this power setting is not exposed on this system'&rem sj >
echo(            return&rem sk >
echo(        }&rem sl >
echo(        foreach ^($mode in $Modes^) {&rem sm >
echo(            $resultId = '{0}-{1}' -f $Id, $mode.ToLowerInvariant^(^)&rem sn >
echo(            $label = '{0} ^({1}^)' -f $Description, $mode&rem so >
echo(            $currentValue = [int]$current.$mode&rem sp >
echo(            if ^($currentValue -eq $Value^) {&rem sq >
echo(                Add-Result -Id $resultId -Description $label -Status Skipped -Detail 'already set'&rem sr >
echo(                continue&rem ss >
echo(            }&rem st >
echo(            if ^($script:Opt['DryRun']^) {&rem su >
echo(                Add-Result -Id $resultId -Description $label -Status DryRun -Detail ^('would change {0} to {1}' -f $currentValue, $Value^)&rem sv >
echo(                continue&rem sw >
echo(            }&rem sx >
echo(            Add-Baseline -Entry @{&rem sy >
echo(                Key = ^('Power^|{0}^|{1}^|{2}^|{3}' -f $scheme, $SubGroup, $Setting, $mode^); Type = 'Power'; Scheme = $scheme&rem sz >
echo(                SubGroup = $SubGroup; Setting = $Setting; Mode = $mode; Value = $currentValue&rem ta >
echo(            }&rem tb >
echo(            Set-PowerValue -Scheme $scheme -SubGroup $SubGroup -Setting $Setting -Mode $mode -Value $Value&rem tc >
echo(            $script:PowerSchemesToApply[$scheme] = $true&rem td >
echo(            $check = Get-PowerSettingIndex -Scheme $scheme -SubGroup $SubGroup -Setting $Setting&rem te >
echo(            if ^($null -eq $check -or [int]$check.$mode -ne $Value^) {&rem tf >
echo(                throw ^('read-back of the {0} value did not match' -f $mode^)&rem tg >
echo(            }&rem th >
echo(            Add-Result -Id $resultId -Description $label -Status Applied -Detail ^('{0} -^> {1}' -f $currentValue, $Value^)
echo(        }&rem ti >
echo(    }&rem tj >
echo(    catch {&rem tk >
echo(        Add-Result -Id $Id -Description $Description -Status Failed -Detail $_.Exception.Message&rem tl >
echo(    }&rem tm >
echo(}&rem tn >
echo(&rem to >
echo(function Invoke-PowerApply {&rem tp >
echo(    [CmdletBinding^(^)]&rem tq >
echo(    param^(^)&rem tr >
echo(    if ^($script:PowerSchemesToApply.Count -eq 0^) { return }&rem ts >
echo(    $active = Get-ActiveSchemeGuid&rem tt >
echo(    foreach ^($scheme in @^($script:PowerSchemesToApply.Keys^)^) {&rem tu >
echo(        if ^($scheme -ne $active^) {&rem tv >
echo(            Write-Log -Level INFO -Message ^('Power scheme {0} is not active; its values apply when it is selected.' -f $scheme^)&rem tw >
echo(            continue&rem tx >
echo(        }&rem ty >
echo(        $result = Invoke-Native -FilePath $script:PowerCfg -Arguments @^('/setactive', $scheme^)&rem tz >
echo(        if ^($result.ExitCode -ne 0^) {&rem ua >
echo(            Add-Result -Id 'power-apply' -Description 'Re-activate the power scheme' -Status Failed -Detail ^('exit {0}: {1}' -f $result.ExitCode, $result.Output.Trim^(^)^)&rem ub >
echo(        }&rem uc >
echo(        else {&rem ud >
echo(            Write-Log -Level INFO -Message 'Power scheme re-activated so the new values take effect.'&rem ue >
echo(        }&rem uf >
echo(    }&rem ug >
echo(    $script:PowerSchemesToApply = @{}&rem uh >
echo(}&rem ui >
echo(&rem uj >
echo(function Set-ServiceStartMode {&rem uk >
echo(    [CmdletBinding^(^)]&rem ul >
echo(    param^(&rem um >
echo(        [Parameter^(Mandatory^)][string]$Name,&rem un >
echo(        [Parameter^(Mandatory^)][ValidateSet^('auto', 'delayed-auto', 'demand', 'disabled'^)][string]$Mode&rem uo >
echo(    ^)&rem up >
echo(    $sc = Join-Path -Path $env:SystemRoot -ChildPath 'System32\sc.exe'&rem uq >
echo(    $result = Invoke-Native -FilePath $sc -Arguments @^('config', $Name, 'start=', $Mode^)&rem ur >
echo(    if ^($result.ExitCode -ne 0^) {&rem us >
echo(        throw ^('sc.exe config failed ^(exit {0}^): {1}' -f $result.ExitCode, $result.Output.Trim^(^)^)&rem ut >
echo(    }&rem uu >
echo(}&rem uv >
echo(&rem uw >
echo(# ----------------------------------------------------------------------------&rem ux >
echo(# System restore point&rem uy >
echo(# ----------------------------------------------------------------------------&rem uz >
echo(function Get-LatestRestoreSequence {&rem va >
echo(    [CmdletBinding^(^)]&rem vb >
echo(    param^(^)&rem vc >
echo(    try {&rem vd >
echo(        $points = @^(Get-ComputerRestorePoint -ErrorAction Stop^)&rem ve >
echo(        if ^($points.Count -eq 0^) { return 0 }&rem vf >
echo(        return [int]^(^($points ^| Measure-Object -Property SequenceNumber -Maximum^).Maximum^)&rem vg >
echo(    }&rem vh >
echo(    catch {&rem vi >
echo(        return 0&rem vj >
echo(    }&rem vk >
echo(}&rem vl >
echo(&rem vm >
echo(function New-TweakRestorePoint {&rem vn >
echo(    [CmdletBinding^(^)]&rem vo >
echo(    param^(^)&rem vp >
echo(    if ^($null -eq ^(Get-Command -Name Checkpoint-Computer -ErrorAction SilentlyContinue^)^) {&rem vq >
echo(        throw 'Checkpoint-Computer is not available on this system.'&rem vr >
echo(    }&rem vs >
echo(    $subKey = 'SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'&rem vt >
echo(    $name = 'SystemRestorePointCreationFrequency'&rem vu >
echo(    $original = Get-RegistryValueState -Hive 'LocalMachine' -SubKey $subKey -Name $name&rem vv >
echo(    $before = Get-LatestRestoreSequence&rem vw >
echo(    try {&rem vx >
echo(        # Windows silently skips a new restore point when one exists from the last 24 hours unless this is 0.&rem vy >
echo(        Set-RegistryValueRaw -Hive 'LocalMachine' -SubKey $subKey -Name $name -Kind DWord -Value 0&rem vz >
echo(        Checkpoint-Computer -Description $script:RestorePointName -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop ^| Out-Null&rem wa >
echo(    }&rem wb >
echo(    finally {&rem wc >
echo(        if ^($original.Existed^) {&rem wd >
echo(            Set-RegistryValueRaw -Hive 'LocalMachine' -SubKey $subKey -Name $name -Kind DWord -Value ^([int]$original.Value^)&rem we >
echo(        }&rem wf >
echo(        else {&rem wg >
echo(            Remove-RegistryValueRaw -Hive 'LocalMachine' -SubKey $subKey -Name $name&rem wh >
echo(        }&rem wi >
echo(    }&rem wj >
echo(    $after = Get-LatestRestoreSequence&rem wk >
echo(    if ^($after -le $before^) {&rem wl >
echo(        throw 'Checkpoint-Computer finished without an error but no new restore point was recorded.'&rem wm >
echo(    }&rem wn >
echo(    return $after&rem wo >
echo(}&rem wp >
echo(&rem wq >
echo(# ----------------------------------------------------------------------------&rem wr >
echo(# Tweak steps&rem ws >
echo(# ----------------------------------------------------------------------------&rem wt >
echo(function Invoke-StepGpuScheduling {&rem wu >
echo(    [CmdletBinding^(^)]&rem wv >
echo(    param^(^)&rem ww >
echo(    if ^($script:OsBuild -lt %WR_BUILD_2004%^) {&rem wx >
echo(        Add-Result -Id 'hags' -Description 'Hardware-accelerated GPU scheduling' -Status Skipped -Detail ^('needs Windows 10 version %WR_VER_2004% ^(build %WR_BUILD_2004%^) or later; this is build {0}' -f $script:OsBuild^)&rem wy >
echo(        return&rem wz >
echo(    }&rem xa >
echo(    Set-TweakRegistry -Id 'hags' -Description 'Hardware-accelerated GPU scheduling ^(HwSchMode = 2^)' -Hive LocalMachine `&rem xb >
echo(        -SubKey 'SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name 'HwSchMode' -Kind DWord -Value 2&rem xc >
echo(    Write-Log -Level INFO -Message 'GPU scheduling only takes effect when the GPU and driver support it ^(WDDM 2.7 or later^).'&rem xd >
echo(    $script:NeedsRestart = $true&rem xe >
echo(}&rem xf >
echo(&rem xg >
echo(function Invoke-StepMmcss {&rem xh >
echo(    [CmdletBinding^(^)]&rem xi >
echo(    param^(^)&rem xj >
echo(    $profileKey = 'SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'&rem xk >
echo(    Set-TweakRegistry -Id 'network-throttling' -Description 'Disable multimedia network throttling ^(NetworkThrottlingIndex^)' -Hive LocalMachine `&rem xl >
echo(        -SubKey $profileKey -Name 'NetworkThrottlingIndex' -Kind DWord -Value %WR_NET_UNLIMITED%
echo(    Set-TweakRegistry -Id 'system-responsiveness' -Description 'Reserve 10 percent CPU for background tasks ^(SystemResponsiveness^)' -Hive LocalMachine `&rem xn >
echo(        -SubKey $profileKey -Name 'SystemResponsiveness' -Kind DWord -Value 10&rem xo >
echo(    # Microsoft documents GPU Priority as unused and treats Priority as 2 whenever the category is High, so only the category is set.&rem xp >
echo(    Set-TweakRegistry -Id 'games-scheduling' -Description 'Games task scheduling category High ^(MMCSS^)' -Hive LocalMachine `&rem xq >
echo(        -SubKey ^($profileKey + '\Tasks\Games'^) -Name 'Scheduling Category' -Kind String -Value 'High' -RequireKey&rem xr >
echo(}&rem xs >
echo(&rem xt >
echo(function Invoke-StepNicPower {&rem xu >
echo(    [CmdletBinding^(^)]&rem xv >
echo(    param^(^)&rem xw >
echo(    $description = 'Network adapter power saving off'&rem xx >
echo(    if ^($script:IsPortable^) {&rem xy >
echo(        Add-Result -Id 'nic-power' -Description $description -Status Skipped -Detail 'portable computer detected; adapter power saving is kept to protect battery life'&rem xz >
echo(        return&rem ya >
echo(    }&rem yb >
echo(    $adapters = @^(Get-NetAdapter -Physical -ErrorAction Stop ^| Where-Object { [string]$_.Status -eq 'Up' }^)&rem yc >
echo(    if ^($adapters.Count -eq 0^) {&rem yd >
echo(        Add-Result -Id 'nic-power' -Description $description -Status Skipped -Detail 'no connected physical network adapters'&rem ye >
echo(        return&rem yf >
echo(    }&rem yg >
echo(    foreach ^($adapter in $adapters^) {&rem yh >
echo(        $name = [string]$adapter.Name&rem yi >
echo(        $id = 'nic-power:' + $name&rem yj >
echo(        $label = '{0} ^({1}^)' -f $description, $name&rem yk >
echo(        try {&rem yl >
echo(            $power = Get-NetAdapterPowerManagement -Name $name -ErrorAction SilentlyContinue&rem ym >
echo(            if ^($null -eq $power^) {&rem yn >
echo(                Add-Result -Id $id -Description $label -Status Skipped -Detail 'adapter does not expose power management'&rem yo >
echo(                continue&rem yp >
echo(            }&rem yq >
echo(            $state = [string]$power.AllowComputerToTurnOffDevice&rem yr >
echo(            if ^($state -ne 'Enabled'^) {&rem ys >
echo(                Add-Result -Id $id -Description $label -Status Skipped -Detail ^('setting is {0}' -f $state^)&rem yt >
echo(                continue&rem yu >
echo(            }&rem yv >
echo(            if ^($script:Opt['DryRun']^) {&rem yw >
echo(                Add-Result -Id $id -Description $label -Status DryRun -Detail 'would disable AllowComputerToTurnOffDevice'&rem yx >
echo(                continue&rem yy >
echo(            }&rem yz >
echo(            Add-Baseline -Entry @{ Key = ^('Nic^|{0}' -f $name^); Type = 'Nic'; Name = $name; Value = $state }&rem za >
echo(            Write-Log -Level INFO -Message ^('Changing this setting restarts adapter {0}; the connection drops for a few seconds.' -f $name^)&rem zb >
echo(            $power.AllowComputerToTurnOffDevice = 'Disabled'&rem zc >
echo(            $power ^| Set-NetAdapterPowerManagement -ErrorAction Stop&rem zd >
echo(            $after = [string]^(Get-NetAdapterPowerManagement -Name $name -ErrorAction Stop^).AllowComputerToTurnOffDevice&rem ze >
echo(            if ^($after -ne 'Disabled'^) { throw ^('the driver still reports {0}' -f $after^) }&rem zf >
echo(            Add-Result -Id $id -Description $label -Status Applied&rem zg >
echo(        }&rem zh >
echo(        catch {&rem zi >
echo(            Add-Result -Id $id -Description $label -Status Failed -Detail $_.Exception.Message&rem zj >
echo(        }&rem zk >
echo(    }&rem zl >
echo(}&rem zm >
echo(&rem zn >
echo(function Invoke-StepPagingExecutive {&rem zo >
echo(    [CmdletBinding^(^)]&rem zp >
echo(    param^(^)&rem zq >
echo(    $description = 'Keep kernel code in RAM ^(DisablePagingExecutive^)'&rem zr >
echo(    if ^($script:RamGb -lt 16^) {&rem zs >
echo(        Add-Result -Id 'paging-executive' -Description $description -Status Skipped -Detail ^('needs 16 GB RAM or more; found {0} GB' -f $script:RamGb^)&rem zt >
echo(        return&rem zu >
echo(    }&rem zv >
echo(    Set-TweakRegistry -Id 'paging-executive' -Description $description -Hive LocalMachine `&rem zw >
echo(        -SubKey 'SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management' -Name 'DisablePagingExecutive' -Kind DWord -Value 1&rem zx >
echo(    $script:NeedsRestart = $true&rem zy >
echo(}&rem zz >
echo(&rem aaa >
echo(function Invoke-StepMenuDelay {&rem aab >
echo(    [CmdletBinding^(^)]&rem aac >
echo(    param^(^)&rem aad >
echo(    $sid = Get-TargetUserSid&rem aae >
echo(    Write-Log -Level INFO -Message ^('Per-user setting is applied to the profile of {0}.' -f $sid^)&rem aaf >
echo(    Set-TweakRegistry -Id 'menu-show-delay' -Description 'Menu show delay 0 ms ^(MenuShowDelay^)' -Hive Users `&rem aag >
echo(        -SubKey ^('{0}\Control Panel\Desktop' -f $sid^) -Name 'MenuShowDelay' -Kind String -Value '0'&rem aah >
echo(    $script:NeedsSignOut = $true&rem aai >
echo(}&rem aaj >
echo(&rem aak >
echo(function Invoke-StepUsbSuspend {&rem aal >
echo(    [CmdletBinding^(^)]&rem aam >
echo(    param^(^)&rem aan >
echo(    $modes = @^('AC'^)&rem aao >
echo(    if ^($script:IsPortable^) {&rem aap >
echo(        Write-Log -Level INFO -Message 'Portable computer: USB selective suspend stays enabled on battery.'&rem aaq >
echo(    }&rem aar >
echo(    else {&rem aas >
echo(        $modes += 'DC'&rem aat >
echo(    }&rem aau >
echo(    Set-TweakPower -Id 'usb-selective-suspend' -Description 'USB selective suspend off' -SubGroup $script:GuidSubUsb `&rem aav >
echo(        -Setting $script:GuidUsbSelectiveSuspend -Modes $modes -Value 0&rem aaw >
echo(}&rem aax >
echo(&rem aay >
echo(function Invoke-StepMouse {&rem aaz >
echo(    [CmdletBinding^(^)]&rem aba >
echo(    param^(^)&rem abb >
echo(    $sid = Get-TargetUserSid&rem abc >
echo(    $key = '{0}\Control Panel\Mouse' -f $sid&rem abd >
echo(    Set-TweakRegistry -Id 'mouse-speed' -Description 'Pointer acceleration off ^(MouseSpeed^)' -Hive Users -SubKey $key -Name 'MouseSpeed' -Kind String -Value '0'&rem abe >
echo(    Set-TweakRegistry -Id 'mouse-threshold1' -Description 'Pointer acceleration off ^(MouseThreshold1^)' -Hive Users -SubKey $key -Name 'MouseThreshold1' -Kind String -Value '0'&rem abf >
echo(    Set-TweakRegistry -Id 'mouse-threshold2' -Description 'Pointer acceleration off ^(MouseThreshold2^)' -Hive Users -SubKey $key -Name 'MouseThreshold2' -Kind String -Value '0'&rem abg >
echo(    $script:NeedsSignOut = $true&rem abh >
echo(}&rem abi >
echo(&rem abj >
echo(function Invoke-StepCpuMinState {&rem abk >
echo(    [CmdletBinding^(^)]&rem abl >
echo(    param^(^)&rem abm >
echo(    Set-TweakPower -Id 'cpu-min-state' -Description 'Minimum processor state 100 percent' -SubGroup $script:GuidSubProcessor `&rem abn >
echo(        -Setting $script:GuidProcThrottleMin -Modes @^('AC'^) -Value 100&rem abo >
echo(}&rem abp >
echo(&rem abq >
echo(function Invoke-StepSysMain {&rem abr >
echo(    [CmdletBinding^(^)]&rem abs >
echo(    param^(^)&rem abt >
echo(    $id = 'sysmain'&rem abu >
echo(    $description = 'Disable SysMain ^(Superfetch^)'&rem abv >
echo(    $media = Get-SystemDriveMediaType&rem abw >
echo(    if ^($media -ne 'SSD'^) {&rem abx >
echo(        Add-Result -Id $id -Description $description -Status Skipped -Detail ^('system drive media type is {0}, not a confirmed SSD' -f $media^)&rem aby >
echo(        return&rem abz >
echo(    }&rem aca >
echo(    if ^($script:RamGb -lt 8^) {&rem acb >
echo(        Add-Result -Id $id -Description $description -Status Skipped -Detail ^('needs 8 GB RAM or more; found {0} GB' -f $script:RamGb^)&rem acc >
echo(        return&rem acd >
echo(    }&rem ace >
echo(    $service = Get-CimInstance -ClassName Win32_Service -Filter ^"Name='SysMain'^" -ErrorAction Stop&rem acf >
echo(    if ^($null -eq $service^) {&rem acg >
echo(        Add-Result -Id $id -Description $description -Status Skipped -Detail 'service not present'&rem ach >
echo(        return&rem aci >
echo(    }&rem acj >
echo(    if ^($service.StartMode -eq 'Disabled'^) {&rem ack >
echo(        Add-Result -Id $id -Description $description -Status Skipped -Detail 'already disabled'&rem acl >
echo(        return&rem acm >
echo(    }&rem acn >
echo(    if ^($script:Opt['DryRun']^) {&rem aco >
echo(        Add-Result -Id $id -Description $description -Status DryRun -Detail ^('would disable the service ^(start mode is {0}^)' -f $service.StartMode^)&rem acp >
echo(        return&rem acq >
echo(    }&rem acr >
echo(    $delayed = $false&rem acs >
echo(    if ^(@^($service.PSObject.Properties.Name^) -contains 'DelayedAutoStart'^) { $delayed = [bool]$service.DelayedAutoStart }&rem act >
echo(    Add-Baseline -Entry @{&rem acu >
echo(        Key = 'Service^|SysMain'; Type = 'Service'; Name = 'SysMain'; StartMode = [string]$service.StartMode&rem acv >
echo(        Delayed = $delayed; WasRunning = ^([string]$service.State -eq 'Running'^)&rem acw >
echo(    }&rem acx >
echo(    Set-ServiceStartMode -Name 'SysMain' -Mode 'disabled'&rem acy >
echo(    if ^([string]$service.State -eq 'Running'^) {&rem acz >
echo(        try {&rem ada >
echo(            Stop-Service -Name 'SysMain' -Force -ErrorAction Stop&rem adb >
echo(        }&rem adc >
echo(        catch {&rem add >
echo(            Write-Log -Level WARN -Message ^('SysMain is disabled but could not be stopped now; it stops at the next restart: {0}' -f $_.Exception.Message^)&rem ade >
echo(        }&rem adf >
echo(    }&rem adg >
echo(    $after = Get-CimInstance -ClassName Win32_Service -Filter ^"Name='SysMain'^" -ErrorAction Stop&rem adh >
echo(    if ^($after.StartMode -ne 'Disabled'^) { throw ^('start mode is still {0} after the change' -f $after.StartMode^) }&rem adi >
echo(    Add-Result -Id $id -Description $description -Status Applied&rem adj >
echo(}&rem adk >
echo(&rem adl >
echo(function Invoke-StepTdr {&rem adm >
echo(    [CmdletBinding^(^)]&rem adn >
echo(    param^(^)&rem ado >
echo(    $key = 'SYSTEM\CurrentControlSet\Control\GraphicsDrivers'&rem adp >
echo(    Write-Log -Level WARN -Message 'Microsoft documents the TDR keys as driver-development settings and advises end users not to change them.'&rem adq >
echo(    Set-TweakRegistry -Id 'tdr-delay' -Description 'GPU timeout 10 s ^(TdrDelay, default 2^)' -Hive LocalMachine -SubKey $key -Name 'TdrDelay' -Kind DWord -Value 10&rem adr >
echo(    Set-TweakRegistry -Id 'tdr-ddi-delay' -Description 'GPU driver wait 10 s ^(TdrDdiDelay, default 5^)' -Hive LocalMachine -SubKey $key -Name 'TdrDdiDelay' -Kind DWord -Value 10&rem ads >
echo(    $script:NeedsRestart = $true&rem adt >
echo(}&rem adu >
echo(&rem adv >
echo(# ----------------------------------------------------------------------------&rem adw >
echo(# Undo&rem adx >
echo(# ----------------------------------------------------------------------------&rem ady >
echo(function Restore-RegistryEntry {&rem adz >
echo(    [CmdletBinding^(^)]&rem aea >
echo(    param^([Parameter^(Mandatory^)]$Entry^)&rem aeb >
echo(    if ^(-not [bool]$Entry.Existed^) {&rem aec >
echo(        Remove-RegistryValueRaw -Hive ^([string]$Entry.Hive^) -SubKey ^([string]$Entry.SubKey^) -Name ^([string]$Entry.Name^)&rem aed >
echo(        return&rem aee >
echo(    }&rem aef >
echo(    $kind = [Enum]::Parse^([Microsoft.Win32.RegistryValueKind], [string]$Entry.Kind^)&rem aeg >
echo(    $value = if ^($kind -eq [Microsoft.Win32.RegistryValueKind]::DWord^) { [int]$Entry.Value } else { [string]$Entry.Value }&rem aeh >
echo(    Set-RegistryValueRaw -Hive ^([string]$Entry.Hive^) -SubKey ^([string]$Entry.SubKey^) -Name ^([string]$Entry.Name^) -Kind $kind -Value $value&rem aei >
echo(}&rem aej >
echo(&rem aek >
echo(function Restore-PowerEntry {&rem ael >
echo(    [CmdletBinding^(^)]&rem aem >
echo(    param^([Parameter^(Mandatory^)]$Entry^)&rem aen >
echo(    Set-PowerValue -Scheme ^([string]$Entry.Scheme^) -SubGroup ^([string]$Entry.SubGroup^) -Setting ^([string]$Entry.Setting^) `&rem aeo >
echo(        -Mode ^([string]$Entry.Mode^) -Value ^([int]$Entry.Value^)&rem aep >
echo(    $script:PowerSchemesToApply[[string]$Entry.Scheme] = $true&rem aeq >
echo(}&rem aer >
echo(&rem aes >
echo(function Restore-ServiceEntry {&rem aet >
echo(    [CmdletBinding^(^)]&rem aeu >
echo(    param^([Parameter^(Mandatory^)]$Entry^)&rem aev >
echo(    $mode = switch ^([string]$Entry.StartMode^) {&rem aew >
echo(        'Auto' { if ^([bool]$Entry.Delayed^) { 'delayed-auto' } else { 'auto' } }&rem aex >
echo(        'Manual' { 'demand' }&rem aey >
echo(        'Disabled' { 'disabled' }&rem aez >
echo(        default { throw ^('Unsupported recorded start mode {0}.' -f $Entry.StartMode^) }&rem afa >
echo(    }&rem afb >
echo(    Set-ServiceStartMode -Name ^([string]$Entry.Name^) -Mode $mode&rem afc >
echo(    if ^([bool]$Entry.WasRunning -and $mode -ne 'disabled'^) {&rem afd >
echo(        try {&rem afe >
echo(            Start-Service -Name ^([string]$Entry.Name^) -ErrorAction Stop&rem aff >
echo(        }&rem afg >
echo(        catch {&rem afh >
echo(            Write-Log -Level WARN -Message ^('{0} was restored but could not be started now: {1}' -f $Entry.Name, $_.Exception.Message^)&rem afi >
echo(        }&rem afj >
echo(    }&rem afk >
echo(}&rem afl >
echo(&rem afm >
echo(function Restore-NicEntry {&rem afn >
echo(    [CmdletBinding^(^)]&rem afo >
echo(    param^([Parameter^(Mandatory^)]$Entry^)&rem afp >
echo(    $power = Get-NetAdapterPowerManagement -Name ^([string]$Entry.Name^) -ErrorAction Stop&rem afq >
echo(    $power.AllowComputerToTurnOffDevice = [string]$Entry.Value&rem afr >
echo(    $power ^| Set-NetAdapterPowerManagement -ErrorAction Stop&rem afs >
echo(}&rem aft >
echo(&rem afu >
echo(function Invoke-Undo {&rem afv >
echo(    [CmdletBinding^(^)]&rem afw >
echo(    param^(^)&rem afx >
echo(    $entries = @^($script:Baseline^)&rem afy >
echo(    if ^($entries.Count -eq 0^) {&rem afz >
echo(        Write-Log -Level WARN -Message ^('Nothing to undo: no recorded values were found in {0}.' -f $script:BaselineFile^)&rem aga >
echo(        return&rem agb >
echo(    }&rem agc >
echo(    Write-Log -Level INFO -Message ^('Restoring {0} recorded value^(s^).' -f $entries.Count^)&rem agd >
echo(    foreach ^($entry in $entries^) {&rem age >
echo(        $id = [string]$entry.Key&rem agf >
echo(        try {&rem agg >
echo(            if ^($script:Opt['DryRun']^) {&rem agh >
echo(                Add-Result -Id $id -Description ^('Restore {0}' -f $entry.Type^) -Status DryRun -Detail 'would restore the recorded value'&rem agi >
echo(                continue&rem agj >
echo(            }&rem agk >
echo(            switch ^([string]$entry.Type^) {&rem agl >
echo(                'Registry' { Restore-RegistryEntry -Entry $entry }&rem agm >
echo(                'Power' { Restore-PowerEntry -Entry $entry }&rem agn >
echo(                'Service' { Restore-ServiceEntry -Entry $entry }&rem ago >
echo(                'Nic' { Restore-NicEntry -Entry $entry }&rem agp >
echo(                default { throw ^('Unknown baseline entry type {0}.' -f $entry.Type^) }&rem agq >
echo(            }&rem agr >
echo(            Add-Result -Id $id -Description ^('Restore {0}' -f $entry.Type^) -Status Restored&rem ags >
echo(        }&rem agt >
echo(        catch {&rem agu >
echo(            Add-Result -Id $id -Description ^('Restore {0}' -f $entry.Type^) -Status Failed -Detail $_.Exception.Message&rem agv >
echo(        }&rem agw >
echo(    }&rem agx >
echo(    if ^(-not $script:Opt['DryRun']^) {&rem agy >
echo(        Invoke-PowerApply&rem agz >
echo(        $failed = @^($script:Results ^| Where-Object { $_.Status -eq 'Failed' }^)&rem aha >
echo(        if ^($failed.Count -eq 0^) {&rem ahb >
echo(            $archive = Join-Path -Path $script:AppDir -ChildPath ^('baseline_restored_{0}.json' -f ^(Get-Date -Format 'yyyyMMdd_HHmmss'^)^)&rem ahc >
echo(            Move-Item -LiteralPath $script:BaselineFile -Destination $archive -Force&rem ahd >
echo(            Write-Log -Level INFO -Message ^('Baseline archived as {0}.' -f $archive^)&rem ahe >
echo(        }&rem ahf >
echo(        else {&rem ahg >
echo(            Write-Log -Level WARN -Message 'Some values could not be restored; the baseline file was kept so /undo can be run again.'&rem ahh >
echo(        }&rem ahi >
echo(    }&rem ahj >
echo(    $script:NeedsRestart = $true&rem ahk >
echo(}&rem ahl >
echo(&rem ahm >
echo(# ----------------------------------------------------------------------------&rem ahn >
echo(# Main flow&rem aho >
echo(# ----------------------------------------------------------------------------&rem ahp >
echo(function Enter-SingleInstance {&rem ahq >
echo(    [CmdletBinding^(^)]&rem ahr >
echo(    param^(^)&rem ahs >
echo(    $script:Mutex = New-Object -TypeName System.Threading.Mutex -ArgumentList @^($false, 'Global\WindowsPerformanceTweaks'^)&rem aht >
echo(    try {&rem ahu >
echo(        $script:MutexHeld = $script:Mutex.WaitOne^(0^)&rem ahv >
echo(    }&rem ahw >
echo(    catch [System.Threading.AbandonedMutexException] {&rem ahx >
echo(        $script:MutexHeld = $true&rem ahy >
echo(    }&rem ahz >
echo(    return $script:MutexHeld&rem aia >
echo(}&rem aib >
echo(&rem aic >
echo(function Wait-ForKey {&rem aid >
echo(    [CmdletBinding^(^)]&rem aie >
echo(    param^(^)&rem aif >
echo(    if ^($script:SkipPause^) { return }&rem aig >
echo(    if ^($null -ne $script:Opt -and $script:Opt['NoPause']^) { return }&rem aih >
echo(    try {&rem aii >
echo(        if ^([Console]::IsInputRedirected^) { return }&rem aij >
echo(        Write-Host 'Press any key to close this window...'&rem aik >
echo(        [void][Console]::ReadKey^($true^)&rem ail >
echo(    }&rem aim >
echo(    catch {&rem ain >
echo(        Write-Log -Level INFO -Message ^('Not waiting for a key press: {0}' -f $_.Exception.Message^)&rem aio >
echo(    }&rem aip >
echo(}&rem aiq >
echo(&rem air >
echo(function Show-Summary {&rem ais >
echo(    [CmdletBinding^(^)]&rem ait >
echo(    param^(^)&rem aiu >
echo(    $applied = @^($script:Results ^| Where-Object { $_.Status -eq 'Applied' -or $_.Status -eq 'Restored' }^).Count&rem aiv >
echo(    $skipped = @^($script:Results ^| Where-Object { $_.Status -eq 'Skipped' }^).Count&rem aiw >
echo(    $failed = @^($script:Results ^| Where-Object { $_.Status -eq 'Failed' }^).Count&rem aix >
echo(    $dry = @^($script:Results ^| Where-Object { $_.Status -eq 'DryRun' }^).Count&rem aiy >
echo(    Write-Log -Level INFO -Message ^('Summary: {0} applied, {1} skipped, {2} failed, {3} dry-run.' -f $applied, $skipped, $failed, $dry^)&rem aiz >
echo(    foreach ^($item in @^($script:Results ^| Where-Object { $_.Status -eq 'Failed' }^)^) {&rem aja >
echo(        Write-Log -Level ERROR -Message ^('Failed: {0} - {1}' -f $item.Description, $item.Detail^)&rem ajb >
echo(    }&rem ajc >
echo(    if ^($failed -gt 0^) {&rem ajd >
echo(        Write-Log -Level WARN -Message 'Finished with errors. Review the messages above or the log file.'&rem aje >
echo(    }&rem ajf >
echo(    elseif ^($dry -gt 0^) {&rem ajg >
echo(        Write-Log -Level INFO -Message 'Dry run complete. Nothing was changed.'&rem ajh >
echo(    }&rem aji >
echo(    else {&rem ajj >
echo(        Write-Log -Level OK -Message 'Finished without errors.'&rem ajk >
echo(    }&rem ajl >
echo(    if ^($script:NeedsRestart -and $dry -eq 0^) {&rem ajm >
echo(        Write-Log -Level INFO -Message 'Restart Windows for all changes to take effect.'&rem ajn >
echo(    }&rem ajo >
echo(    if ^($script:NeedsSignOut -and -not $script:NeedsRestart -and $dry -eq 0^) {&rem ajp >
echo(        Write-Log -Level INFO -Message 'Sign out and back in for the per-user changes to take effect.'&rem ajq >
echo(    }&rem ajr >
echo(    if ^($null -ne $script:LogFile^) {&rem ajs >
echo(        Write-Log -Level INFO -Message ^('Log file: {0}' -f $script:LogFile^)&rem ajt >
echo(    }&rem aju >
echo(    Write-Log -Level INFO -Message 'To revert the changes made by this script, run it again with /undo.'&rem ajv >
echo(}&rem ajw >
echo(&rem ajx >
echo(function Invoke-Main {&rem ajy >
echo(    [CmdletBinding^(^)]&rem ajz >
echo(    param^(^)&rem aka >
echo(    $script:Opt = ConvertFrom-ArgumentString -Text $env:OPTWIN_ARGS&rem akb >
echo(    $opt = $script:Opt&rem akc >
echo(&rem akd >
echo(    if ^($opt['Help'] -or $opt['Unknown'].Count -gt 0^) {&rem ake >
echo(        if ^($opt['Unknown'].Count -gt 0^) {&rem akf >
echo(            Write-Host ^('Unknown option^(s^): {0}' -f ^($opt['Unknown'] -join ' '^)^) -ForegroundColor Red&rem akg >
echo(        }&rem akh >
echo(        Show-Usage&rem aki >
echo(        $script:ExitCode = if ^($opt['Unknown'].Count -gt 0^) { 2 } else { 0 }&rem akj >
echo(        return&rem akk >
echo(    }&rem akl >
echo(&rem akm >
echo(    if ^($ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage'^) {&rem akn >
echo(        Write-Log -Level ERROR -Message ^('PowerShell is running in {0} mode ^(for example under an application control policy^); this script needs FullLanguage.' -f $ExecutionContext.SessionState.LanguageMode^)&rem ako >
echo(        $script:ExitCode = 3&rem akp >
echo(        return&rem akq >
echo(    }&rem akr >
echo(    if ^($PSVersionTable.PSVersion.Major -lt 5^) {&rem aks >
echo(        Write-Log -Level ERROR -Message 'Windows PowerShell 5.1 or later is required.'&rem akt >
echo(        $script:ExitCode = 3&rem aku >
echo(        return&rem akv >
echo(    }&rem akw >
echo(&rem akx >
echo(    $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop&rem aky >
echo(    $script:OsBuild = [int]$os.BuildNumber&rem akz >
echo(    if ^([int]$os.ProductType -ne 1 -or $script:OsBuild -lt %WR_BUILD_WIN10%^) {&rem ala >
echo(        Write-Log -Level ERROR -Message ^('Only Windows 10 and Windows 11 client editions are supported ^(found {0}, build {1}^).' -f $os.Caption, $script:OsBuild^)&rem alb >
echo(        $script:ExitCode = 3&rem alc >
echo(        return&rem ald >
echo(    }&rem ale >
echo(&rem alf >
echo(    if ^(-not ^(Test-Elevated^)^) {&rem alg >
echo(        if ^($opt['NoElevate']^) {&rem alh >
echo(            Write-Log -Level ERROR -Message 'Administrator rights are required. Run this script as administrator.'&rem ali >
echo(            $script:ExitCode = 4&rem alj >
echo(            return&rem alk >
echo(        }&rem all >
echo(        Write-Log -Level INFO -Message 'Administrator rights are required. Requesting elevation ^(UAC prompt^)...'&rem alm >
echo(        try {&rem aln >
echo(            $startArgs = @{ FilePath = $env:OPTWIN_SELF; Verb = 'RunAs' }&rem alo >
echo(            if ^(-not [string]::IsNullOrWhiteSpace^($env:OPTWIN_ARGS^)^) { $startArgs['ArgumentList'] = $env:OPTWIN_ARGS }&rem alp >
echo(            Start-Process @startArgs&rem alq >
echo(            $script:SkipPause = $true&rem alr >
echo(            $script:ExitCode = 0&rem als >
echo(        }&rem alt >
echo(        catch {&rem alu >
echo(            Write-Log -Level ERROR -Message ^('Elevation failed or was cancelled: {0}' -f $_.Exception.Message^)&rem alv >
echo(            $script:ExitCode = 4&rem alw >
echo(        }&rem alx >
echo(        return&rem aly >
echo(    }&rem alz >
echo(&rem ama >
echo(    if ^(-not ^(Enter-SingleInstance^)^) {&rem amb >
echo(        Write-Log -Level ERROR -Message 'Another instance of this script is already running.'&rem amc >
echo(        $script:ExitCode = 3&rem amd >
echo(        return&rem ame >
echo(    }&rem amf >
echo(&rem amg >
echo(    try {&rem amh >
echo(        New-Item -ItemType Directory -Path ^(Join-Path -Path $script:AppDir -ChildPath 'logs'^) -Force ^| Out-Null&rem ami >
echo(        Set-AdminOnlyDirectory -Path $script:AppDir&rem amj >
echo(    }&rem amk >
echo(    catch {&rem aml >
echo(        Write-Log -Level ERROR -Message ^('Cannot create {0}: {1}' -f $script:AppDir, $_.Exception.Message^)&rem amm >
echo(        $script:ExitCode = 3&rem amn >
echo(        return&rem amo >
echo(    }&rem amp >
echo(    $script:LogFile = Join-Path -Path ^(Join-Path -Path $script:AppDir -ChildPath 'logs'^) -ChildPath ^('optimize_{0}.log' -f ^(Get-Date -Format 'yyyyMMdd_HHmmss'^)^)&rem amq >
echo(&rem amr >
echo(    $computer = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop&rem ams >
echo(    $bytesPerGiB = 1073741824&rem amt >
echo(    $script:RamGb = [math]::Round^(^([double]$computer.TotalPhysicalMemory^) / $bytesPerGiB, 1^)&rem amu >
echo(    $script:IsPortable = Test-PortableComputer&rem amv >
echo(&rem amw >
echo(    Write-Log -Level INFO -Message ^('Windows performance tweaks {0}' -f $script:Version^)&rem amx >
echo(    Write-Log -Level INFO -Message ^('{0}, build {1}, PowerShell {2}, 64-bit process: {3}' -f $os.Caption, $script:OsBuild, $PSVersionTable.PSVersion, [Environment]::Is64BitProcess^)&rem amy >
echo(    Write-Log -Level INFO -Message ^('User {0}, RAM {1} GB, portable computer: {2}' -f [Security.Principal.WindowsIdentity]::GetCurrent^(^).Name, $script:RamGb, $script:IsPortable^)&rem amz >
echo(    Write-Log -Level INFO -Message ^('Options: {0}' -f ^(^($opt.Keys ^| Where-Object { $opt[$_] -is [bool] -and $opt[$_] } ^| Sort-Object^) -join ', '^)^)&rem ana >
echo(&rem anb >
echo(    Import-Baseline&rem anc >
echo(&rem and >
echo(    if ^($opt['Undo']^) {&rem ane >
echo(        Invoke-Undo&rem anf >
echo(        Show-Summary&rem ang >
echo(        $script:ExitCode = if ^(@^($script:Results ^| Where-Object { $_.Status -eq 'Failed' }^).Count -gt 0^) { 1 } else { 0 }&rem anh >
echo(        return&rem ani >
echo(    }&rem anj >
echo(&rem ank >
echo(    if ^($opt['DryRun']^) {&rem anl >
echo(        Write-Log -Level DRY -Message 'Dry run: nothing will be changed.'&rem anm >
echo(    }&rem ann >
echo(    elseif ^($opt['NoRestorePoint']^) {&rem ano >
echo(        Write-Log -Level WARN -Message 'Skipping the restore point ^(/norestorepoint^). The built-in /undo still works.'&rem anp >
echo(    }&rem anq >
echo(    else {&rem anr >
echo(        Write-Log -Level INFO -Message 'Creating a system restore point...'&rem ans >
echo(        try {&rem ant >
echo(            $sequence = New-TweakRestorePoint&rem anu >
echo(            Write-Log -Level OK -Message ^('Restore point created ^(sequence number {0}^).' -f $sequence^)&rem anv >
echo(        }&rem anw >
echo(        catch {&rem anx >
echo(            Write-Log -Level ERROR -Message ^('Could not create a restore point: {0}' -f $_.Exception.Message^)&rem any >
echo(            Write-Log -Level ERROR -Message 'No changes were made. Turn on System Protection for the system drive, or run again with /norestorepoint.'&rem anz >
echo(            $script:ExitCode = 5&rem aoa >
echo(            return&rem aob >
echo(        }&rem aoc >
echo(    }&rem aod >
echo(&rem aoe >
echo(    $steps = New-Object -TypeName 'System.Collections.Generic.List[object]'&rem aof >
echo(    $steps.Add^(@{ Name = 'Hardware-accelerated GPU scheduling'; Run = { Invoke-StepGpuScheduling } }^)&rem aog >
echo(    $steps.Add^(@{ Name = 'Multimedia scheduler ^(network throttling, responsiveness, games task^)'; Run = { Invoke-StepMmcss } }^)&rem aoh >
echo(    $steps.Add^(@{ Name = 'Network adapter power saving'; Run = { Invoke-StepNicPower } }^)&rem aoi >
echo(    $steps.Add^(@{ Name = 'Keep kernel code in RAM'; Run = { Invoke-StepPagingExecutive } }^)&rem aoj >
echo(    $steps.Add^(@{ Name = 'Menu show delay'; Run = { Invoke-StepMenuDelay } }^)&rem aok >
echo(    $steps.Add^(@{ Name = 'USB selective suspend'; Run = { Invoke-StepUsbSuspend } }^)&rem aol >
echo(    if ^($opt['Mouse']^) { $steps.Add^(@{ Name = 'Pointer acceleration'; Run = { Invoke-StepMouse } }^) }&rem aom >
echo(    if ^($opt['Cpu']^) { $steps.Add^(@{ Name = 'Minimum processor state'; Run = { Invoke-StepCpuMinState } }^) }&rem aon >
echo(    if ^($opt['SysMain']^) { $steps.Add^(@{ Name = 'SysMain ^(Superfetch^)'; Run = { Invoke-StepSysMain } }^) }&rem aoo >
echo(    if ^($opt['Tdr']^) { $steps.Add^(@{ Name = 'GPU timeout ^(TDR^)'; Run = { Invoke-StepTdr } }^) }&rem aop >
echo(&rem aoq >
echo(    $notSelected = @^(^)&rem aor >
echo(    if ^(-not $opt['Mouse']^) { $notSelected += '/mouse' }&rem aos >
echo(    if ^(-not $opt['Cpu']^) { $notSelected += '/cpu' }&rem aot >
echo(    if ^(-not $opt['SysMain']^) { $notSelected += '/sysmain' }&rem aou >
echo(    if ^(-not $opt['Tdr']^) { $notSelected += '/tdr' }&rem aov >
echo(    if ^($notSelected.Count -gt 0^) {&rem aow >
echo(        Write-Log -Level INFO -Message ^('Optional tweaks not selected: {0} ^(or /all^).' -f ^($notSelected -join ' '^)^)&rem aox >
echo(    }&rem aoy >
echo(&rem aoz >
echo(    $index = 0&rem apa >
echo(    foreach ^($step in $steps^) {&rem apb >
echo(        $index++&rem apc >
echo(        Write-Log -Level INFO -Message ^('[{0}/{1}] {2}' -f $index, $steps.Count, $step['Name']^)&rem apd >
echo(        try {&rem ape >
echo(            ^& $step['Run']&rem apf >
echo(        }&rem apg >
echo(        catch {&rem aph >
echo(            Add-Result -Id ^([string]$step['Name']^) -Description ^([string]$step['Name']^) -Status Failed -Detail $_.Exception.Message&rem api >
echo(        }&rem apj >
echo(    }&rem apk >
echo(&rem apl >
echo(    try {&rem apm >
echo(        Invoke-PowerApply&rem apn >
echo(    }&rem apo >
echo(    catch {&rem app >
echo(        Add-Result -Id 'power-apply' -Description 'Re-activate the power scheme' -Status Failed -Detail $_.Exception.Message&rem apq >
echo(    }&rem apr >
echo(&rem aps >
echo(    Show-Summary&rem apt >
echo(    $script:ExitCode = if ^(@^($script:Results ^| Where-Object { $_.Status -eq 'Failed' }^).Count -gt 0^) { 1 } else { 0 }&rem apu >
echo(}&rem apv >
echo(&rem apw >
echo(# OPTWIN_NORUN lets the test suite load the functions above without running them.&rem apx >
echo(if ^([string]::IsNullOrEmpty^($env:OPTWIN_NORUN^)^) {&rem apy >
echo(    try {&rem apz >
echo(        Invoke-Main&rem aqa >
echo(    }&rem aqb >
echo(    catch {&rem aqc >
echo(        $script:ExitCode = 1&rem aqd >
echo(        Write-Log -Level ERROR -Message ^('Unexpected error: {0}' -f $_.Exception.Message^)&rem aqe >
echo(        Write-Log -Level ERROR -Message ^('At: {0}' -f $_.ScriptStackTrace^)&rem aqf >
echo(    }&rem aqg >
echo(    finally {&rem aqh >
echo(        if ^($script:MutexHeld -and $null -ne $script:Mutex^) { $script:Mutex.ReleaseMutex^(^) }&rem aqi >
echo(    }&rem aqj >
echo(    Wait-ForKey&rem aqk >
echo(    exit $script:ExitCode&rem aql >
echo(}&rem aqm >
) > "%WR_PS1%"
if not exist "%WR_PS1%" (
    echo ERROR: Could not write the helper script.
    exit /b 1
)
exit /b 0

