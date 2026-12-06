@echo off
rem Purpose: remove empty and duplicate PATH entries.

setlocal EnableExtensions DisableDelayedExpansion
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" >nul 2>&1
if errorlevel 1 (
    echo ERROR: Could not change to %SystemRoot%\System32.
    exit /b 1
)


if not defined WINDOWSRESCUE_EXTRACT set "WINDOWSRESCUE_EXTRACT="
    set "WR_RAND=%RANDOM%"
    set "WR_PS1=%TEMP%\windowsrescue_path_%WR_RAND%_%RANDOM%.ps1"
    if defined WINDOWSRESCUE_EXTRACT set "WR_PS1=%WINDOWSRESCUE_EXTRACT%"
call :write_ps1
if errorlevel 1 exit /b 1
if defined WINDOWSRESCUE_EXTRACT exit /b 0

if "%~1"=="" (
    "%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -File "%WR_PS1%"
) else (
    "%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -File "%WR_PS1%" "%~1"
)
set "RC=%ERRORLEVEL%"
del /f /q "%WR_PS1%" >nul 2>&1
if errorlevel 1 echo Warning: the previous command failed.
call :pause_end
exit /b %RC%

rem Subroutine :write_ps1.
:write_ps1
set /a WR_BROADCAST_MS=5000
(
echo(# Remove empty and duplicate PATH entries. Missing folders are reported and kept.&rem a >
echo(param^(&rem b >
echo(    [switch]$Yes&rem c >
echo(^)&rem d >
echo(&rem e >
echo($ErrorActionPreference = 'Stop'&rem f >
echo($script:PathLimit = 32767&rem g >
echo(&rem h >
echo(function Repair-PathValue {&rem i >
echo(    ^<#&rem j >
echo(    .SYNOPSIS&rem k >
echo(        Returns a cleaned PATH value. Missing targets are kept. Empty entries and case-insensitive duplicates are removed.&rem l >
echo(    #^>
echo(    [CmdletBinding^(^)]&rem m >
echo(    param^(&rem n >
echo(        [AllowNull^(^)][AllowEmptyString^(^)][string]$Value&rem o >
echo(    ^)&rem p >
echo(    $entries = New-Object System.Collections.Generic.List[string]&rem q >
echo(    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ^([System.StringComparer]::OrdinalIgnoreCase^)&rem r >
echo(    $missing = New-Object System.Collections.Generic.List[string]&rem s >
echo(    $emptyRemoved = 0&rem t >
echo(    $duplicatesRemoved = 0&rem u >
echo(    if ^(-not [string]::IsNullOrEmpty^($Value^)^) {&rem v >
echo(        foreach ^($raw in $Value.Split^(';'^)^) {&rem w >
echo(            $entry = $raw.Trim^(^)&rem x >
echo(            if ^($entry.Length -ge 2 -and $entry.StartsWith^('^"'^) -and $entry.EndsWith^('^"'^)^) {&rem y >
echo(                $entry = $entry.Substring^(1, $entry.Length - 2^).Trim^(^)&rem z >
echo(            }&rem aa >
echo(            if ^([string]::IsNullOrWhiteSpace^($entry^)^) {&rem ab >
echo(                $emptyRemoved++&rem ac >
echo(                continue&rem ad >
echo(            }&rem ae >
echo(            if ^($entry.Length -gt 3 -and $entry.EndsWith^('\'^)^) {&rem af >
echo(                $entry = $entry.TrimEnd^('\'^)&rem ag >
echo(            }&rem ah >
echo(            if ^(-not $seen.Add^($entry^)^) {&rem ai >
echo(                $duplicatesRemoved++&rem aj >
echo(                continue&rem ak >
echo(            }&rem al >
echo(            $hasVariable = $entry.Contains^('%%'^)&rem am >
echo(            $expanded = [Environment]::ExpandEnvironmentVariables^($entry^)&rem an >
echo(            if ^(-not $hasVariable -and -not ^(Test-Path -LiteralPath $expanded^)^) {&rem ao >
echo(                $missing.Add^($entry^)&rem ap >
echo(            }&rem aq >
echo(            elseif ^($hasVariable -and -not ^(Test-Path -LiteralPath $expanded^)^) {&rem ar >
echo(                $missing.Add^($entry^)&rem as >
echo(            }&rem at >
echo(            $entries.Add^($entry^)&rem au >
echo(        }&rem av >
echo(    }&rem aw >
echo(    $cleaned = ^($entries -join ';'^)&rem ax >
echo(    return [pscustomobject]@{&rem ay >
echo(        Value              = $cleaned&rem az >
echo(        Entries            = @^($entries^)&rem ba >
echo(        EmptyRemoved       = $emptyRemoved&rem bb >
echo(        DuplicatesRemoved  = $duplicatesRemoved&rem bc >
echo(        MissingKept        = @^($missing^)&rem bd >
echo(        Changed            = ^($cleaned -ne $Value^)&rem be >
echo(    }&rem bf >
echo(}&rem bg >
echo(&rem bh >
echo(function Write-RescueLog {&rem bi >
echo(    param^([string]$Level, [string]$Message^)&rem bj >
echo(    $line = '{0} [{1}] {2}' -f ^(Get-Date -Format 'yyyy-MM-dd HH:mm:ss'^), $Level, $Message&rem bk >
echo(    Write-Host $line&rem bl >
echo(    if ^($script:RescueLog^) {&rem bm >
echo(        Add-Content -LiteralPath $script:RescueLog -Value $line -Encoding UTF8&rem bn >
echo(    }&rem bo >
echo(}&rem bp >
echo(&rem bq >
echo(function Get-PathState {&rem br >
echo(    param^(&rem bs >
echo(        [Parameter^(Mandatory^)][Microsoft.Win32.RegistryKey]$Root,&rem bt >
echo(        [Parameter^(Mandatory^)][string]$SubKey&rem bu >
echo(    ^)&rem bv >
echo(    $key = $Root.OpenSubKey^($SubKey, $false^)&rem bw >
echo(    if ^(-not $key^) {&rem bx >
echo(        return [pscustomobject]@{ Present = $false; Kind = [Microsoft.Win32.RegistryValueKind]::ExpandString; Value = '' }&rem by >
echo(    }&rem bz >
echo(    try {&rem ca >
echo(        if ^(@^($key.GetValueNames^(^)^) -notcontains 'Path'^) {&rem cb >
echo(            return [pscustomobject]@{ Present = $false; Kind = [Microsoft.Win32.RegistryValueKind]::ExpandString; Value = '' }&rem cc >
echo(        }&rem cd >
echo(        $kind = $key.GetValueKind^('Path'^)&rem ce >
echo(        $value = [string]$key.GetValue^('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames^)&rem cf >
echo(        return [pscustomobject]@{ Present = $true; Kind = $kind; Value = $value }&rem cg >
echo(    }&rem ch >
echo(    finally {&rem ci >
echo(        $key.Close^(^)&rem cj >
echo(    }&rem ck >
echo(}&rem cl >
echo(&rem cm >
echo(function Set-PathState {&rem cn >
echo(    param^(&rem co >
echo(        [Parameter^(Mandatory^)][Microsoft.Win32.RegistryKey]$Root,&rem cp >
echo(        [Parameter^(Mandatory^)][string]$SubKey,&rem cq >
echo(        [Parameter^(Mandatory^)][Microsoft.Win32.RegistryValueKind]$Kind,&rem cr >
echo(        [Parameter^(Mandatory^)][string]$Value&rem cs >
echo(    ^)&rem ct >
echo(    if ^($Value.Length -gt $script:PathLimit^) {&rem cu >
echo(        throw ^"The PATH value is $^($Value.Length^) characters, above the $script:PathLimit character environment limit.^"&rem cv >
echo(    }&rem cw >
echo(    $key = $Root.CreateSubKey^($SubKey^)&rem cx >
echo(    try {&rem cy >
echo(        $key.SetValue^('Path', $Value, $Kind^)&rem cz >
echo(        $readBack = [string]$key.GetValue^('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames^)&rem da >
echo(        if ^($readBack -ne $Value^) {&rem db >
echo(            throw 'The PATH value read back from the registry does not match what was written.'&rem dc >
echo(        }&rem dd >
echo(    }&rem de >
echo(    finally {&rem df >
echo(        $key.Close^(^)&rem dg >
echo(    }&rem dh >
echo(}&rem di >
echo(&rem dj >
echo(function Send-SettingChange {&rem dk >
echo(    $signature = @'&rem dl >
echo([DllImport^(^"user32.dll^", SetLastError = true, CharSet = CharSet.Auto^)]&rem dm >
echo(public static extern IntPtr SendMessageTimeout^(IntPtr hWnd, uint Msg, UIntPtr wParam, string lParam, uint fuFlags, uint uTimeout, out UIntPtr lpdwResult^);&rem dn >
echo('@&rem do >
echo(    $type = Add-Type -MemberDefinition $signature -Name 'Win32SettingChange' -Namespace 'WindowsRescue' -PassThru&rem dp >
echo(    $result = [UIntPtr]::Zero&rem dq >
echo(    [void]$type::SendMessageTimeout^([IntPtr]0xffff, 0x1a, [UIntPtr]::Zero, 'Environment', 2, %WR_BROADCAST_MS%, [ref]$result^)&rem dr >
echo(}&rem ds >
echo(&rem dt >
echo(function Repair-OnePath {&rem du >
echo(    param^(&rem dv >
echo(        [Parameter^(Mandatory^)][string]$Name,&rem dw >
echo(        [Parameter^(Mandatory^)][Microsoft.Win32.RegistryKey]$Root,&rem dx >
echo(        [Parameter^(Mandatory^)][string]$SubKey&rem dy >
echo(    ^)&rem dz >
echo(    $state = Get-PathState -Root $Root -SubKey $SubKey&rem ea >
echo(    $cleaned = Repair-PathValue -Value $state.Value&rem eb >
echo(    Write-RescueLog -Level 'INFO' -Message ^(^"{0} PATH: empty removed {1}, duplicates removed {2}, missing kept {3}.^" -f $Name, $cleaned.EmptyRemoved, $cleaned.DuplicatesRemoved, $cleaned.MissingKept.Count^)&rem ec >
echo(    foreach ^($missing in $cleaned.MissingKept^) {&rem ed >
echo(        Write-RescueLog -Level 'INFO' -Message ^(^"{0} PATH kept a target that is not present now: {1}^" -f $Name, $missing^)&rem ee >
echo(    }&rem ef >
echo(    if ^(-not $cleaned.Changed^) {&rem eg >
echo(        Write-RescueLog -Level 'OK' -Message ^"$Name PATH does not need changes.^"&rem eh >
echo(        return $false&rem ei >
echo(    }&rem ej >
echo(    if ^([string]::IsNullOrEmpty^($cleaned.Value^) -and -not [string]::IsNullOrEmpty^($state.Value^)^) {&rem ek >
echo(        throw ^"$Name PATH would be empty after cleaning, so it was not written.^"&rem el >
echo(    }&rem em >
echo(    $kind = if ^($state.Present^) { $state.Kind } elseif ^($cleaned.Value.Contains^('%%'^)^) { [Microsoft.Win32.RegistryValueKind]::ExpandString } else { [Microsoft.Win32.RegistryValueKind]::String }&rem en >
echo(    Set-PathState -Root $Root -SubKey $SubKey -Kind $kind -Value $cleaned.Value&rem eo >
echo(    Write-RescueLog -Level 'OK' -Message ^"$Name PATH updated as $kind.^"&rem ep >
echo(    return $true&rem eq >
echo(}&rem er >
echo(&rem es >
echo(if ^($MyInvocation.InvocationName -ne '.'^) {&rem et >
echo(    $logDir = Join-Path $env:LOCALAPPDATA 'WindowsRescue'&rem eu >
echo(    if ^(-not ^(Test-Path -LiteralPath $logDir^)^) {&rem ev >
echo(        New-Item -ItemType Directory -Path $logDir -Force ^| Out-Null&rem ew >
echo(    }&rem ex >
echo(    $script:RescueLog = Join-Path $logDir ^('path_{0}.log' -f ^(Get-Date -Format 'yyyyMMdd_HHmmss'^)^)&rem ey >
echo(    $backupDir = Join-Path $env:USERPROFILE 'PATH_Backup'&rem ez >
echo(    if ^(-not ^(Test-Path -LiteralPath $backupDir^)^) {&rem fa >
echo(        New-Item -ItemType Directory -Path $backupDir -Force ^| Out-Null&rem fb >
echo(    }&rem fc >
echo(    $backup = Join-Path $backupDir ^('PATH_backup_{0}.txt' -f ^(Get-Date -Format 'yyyyMMdd_HHmmss'^)^)&rem fd >
echo(    $user = Get-PathState -Root ^([Microsoft.Win32.Registry]::CurrentUser^) -SubKey 'Environment'&rem fe >
echo(    $machine = $null&rem ff >
echo(    $isAdmin = ^([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent^(^)^).IsInRole^([Security.Principal.WindowsBuiltInRole]::Administrator^)&rem fg >
echo(    $lines = @^('USER', $user.Kind.ToString^(^), $user.Value^)&rem fh >
echo(    if ^($isAdmin^) {&rem fi >
echo(        $machine = Get-PathState -Root ^([Microsoft.Win32.Registry]::LocalMachine^) -SubKey 'SYSTEM\CurrentControlSet\Control\Session Manager\Environment'&rem fj >
echo(        $lines += @^('MACHINE', $machine.Kind.ToString^(^), $machine.Value^)&rem fk >
echo(    }&rem fl >
echo(    [IO.File]::WriteAllLines^($backup, $lines^)&rem fm >
echo(    Write-RescueLog -Level 'INFO' -Message ^"Backup: $backup^"&rem fn >
echo(    $userClean = Repair-PathValue -Value $user.Value&rem fo >
echo(    $machineClean = $null&rem fp >
echo(    if ^($machine^) { $machineClean = Repair-PathValue -Value $machine.Value }&rem fq >
echo(    $willChange = $userClean.Changed -or ^($machineClean -and $machineClean.Changed^)&rem fr >
echo(    if ^(-not $willChange^) {&rem fs >
echo(        Write-RescueLog -Level 'OK' -Message 'No PATH changes are required.'&rem ft >
echo(        exit 0&rem fu >
echo(    }&rem fv >
echo(    if ^(-not $Yes^) {&rem fw >
echo(        try {&rem fx >
echo(            if ^([Console]::IsInputRedirected^) {&rem fy >
echo(                Write-RescueLog -Level 'ERROR' -Message 'Changes are required. Re-run with /y to apply them without a prompt.'&rem fz >
echo(                exit 2&rem ga >
echo(            }&rem gb >
echo(        }&rem gc >
echo(        catch {&rem gd >
echo(            exit 2&rem ge >
echo(        }&rem gf >
echo(        $answer = Read-Host 'Apply the PATH changes? [Y/N]'&rem gg >
echo(        if ^($answer -notmatch '^^^(?i:y^(es^)?^)$'^) {&rem gh >
echo(            Write-RescueLog -Level 'INFO' -Message 'No changes were written.'&rem gi >
echo(            exit 0&rem gj >
echo(        }&rem gk >
echo(    }&rem gl >
echo(    $wrote = $false&rem gm >
echo(    try {&rem gn >
echo(        if ^($userClean.Changed^) {&rem go >
echo(            $wrote = ^(Repair-OnePath -Name 'User' -Root ^([Microsoft.Win32.Registry]::CurrentUser^) -SubKey 'Environment'^) -or $wrote&rem gp >
echo(        }&rem gq >
echo(        if ^($machineClean -and $machineClean.Changed^) {&rem gr >
echo(            $wrote = ^(Repair-OnePath -Name 'System' -Root ^([Microsoft.Win32.Registry]::LocalMachine^) -SubKey 'SYSTEM\CurrentControlSet\Control\Session Manager\Environment'^) -or $wrote&rem gs >
echo(        }&rem gt >
echo(        if ^($wrote^) {&rem gu >
echo(            Send-SettingChange&rem gv >
echo(            Write-RescueLog -Level 'OK' -Message 'PATH repair finished. Open a new command prompt to use it.'&rem gw >
echo(        }&rem gx >
echo(    }&rem gy >
echo(    catch {&rem gz >
echo(        Write-RescueLog -Level 'ERROR' -Message $_.Exception.Message&rem ha >
echo(        Write-RescueLog -Level 'ERROR' -Message ^"The backup is $backup^"&rem hb >
echo(        exit 1&rem hc >
echo(    }&rem hd >
echo(    exit 0&rem he >
echo(}&rem hf >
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

