@echo off
rem Purpose: shared disk-repair helper used by the drive scripts.

setlocal EnableExtensions DisableDelayedExpansion
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" >nul 2>&1
if errorlevel 1 (
    echo ERROR: Could not change to %SystemRoot%\System32.
    exit /b 1
)

if defined WINDOWSRESCUE_EXTRACT goto :admin_ok
fltmc >nul 2>&1
if not errorlevel 1 goto :admin_ok
net session >nul 2>&1
if not errorlevel 1 goto :admin_ok
echo This script requires administrator privileges.
echo Right-click it and select "Run as administrator".
call :pause_end
exit /b 1

:admin_ok


if not defined WINDOWSRESCUE_EXTRACT set "WINDOWSRESCUE_EXTRACT="
    set "WR_RAND=%RANDOM%"
    set "WR_PS1=%TEMP%\windowsrescue_drive_%WR_RAND%_%RANDOM%.ps1"
    if defined WINDOWSRESCUE_EXTRACT set "WR_PS1=%WINDOWSRESCUE_EXTRACT%"
call :write_ps1
if errorlevel 1 exit /b 1
if defined WINDOWSRESCUE_EXTRACT exit /b 0

"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -File "%WR_PS1%" %*
set "RC=%ERRORLEVEL%"
del /f /q "%WR_PS1%" >nul 2>&1
if errorlevel 1 echo Warning: the previous command failed.
call :pause_end
exit /b %RC%

rem Subroutine :write_ps1.
:write_ps1
(
echo(# Decide and run a chkdsk pass for the system volume.&rem a >
echo(# Get-DriveRepairPlan is pure: it never starts chkdsk and never reboots.&rem b >
echo(param^(&rem c >
echo(    [Parameter^(Position = 0^)]&rem d >
echo(    [ValidateSet^('quick', 'mid', 'max'^)]&rem e >
echo(    [string]$Level = 'quick'&rem f >
echo(^)&rem g >
echo(&rem h >
echo($ErrorActionPreference = 'Stop'&rem i >
echo($script:RepairLevel = $Level&rem j >
echo(&rem k >
echo(function Get-DriveRepairPlan {&rem l >
echo(    ^<#&rem m >
echo(    .SYNOPSIS&rem n >
echo(        Chooses the next chkdsk action from the file system, repair level, and an optional scan exit code.&rem o >
echo(    #^>
echo(    [CmdletBinding^(^)]&rem p >
echo(    param^(&rem q >
echo(        [Parameter^(Mandatory^)][string]$FileSystem,&rem r >
echo(        [Parameter^(Mandatory^)][ValidateSet^('quick', 'mid', 'max'^)][string]$Level,&rem s >
echo(        [int]$ScanExit = -1,&rem t >
echo(        [bool]$BadClusters = $false&rem u >
echo(    ^)&rem v >
echo(    $normalized = $FileSystem.Trim^(^).ToUpperInvariant^(^)&rem w >
echo(    $isNtfs = $normalized -eq 'NTFS'&rem x >
echo(    $isFat = $normalized.StartsWith^('FAT'^)&rem y >
echo(    if ^(-not $isNtfs -and -not $isFat^) {&rem z >
echo(        return [pscustomobject]@{&rem aa >
echo(            Action       = 'unsupported'&rem ab >
echo(            Arguments    = @^(^)&rem ac >
echo(            PromptReboot = $false&rem ad >
echo(            Message      = ^"File system $FileSystem is not repaired by chkdsk in this script.^"&rem ae >
echo(        }&rem af >
echo(    }&rem ag >
echo(    $clean = $ScanExit -eq 0 -or $ScanExit -eq 1&rem ah >
echo(    if ^($ScanExit -ge 0^) {&rem ai >
echo(        if ^($clean -or $Level -eq 'quick'^) {&rem aj >
echo(            $message = if ^($clean^) {&rem ak >
echo(                'No offline repair is required.'&rem al >
echo(            }&rem am >
echo(            else {&rem an >
echo(                'Problems remain. Run the mid repair to schedule an offline fix. This quick check does not restart the PC.'&rem ao >
echo(            }&rem ap >
echo(            return [pscustomobject]@{&rem aq >
echo(                Action       = 'done'&rem ar >
echo(                Arguments    = @^(^)&rem as >
echo(                PromptReboot = $false&rem at >
echo(                Message      = $message&rem au >
echo(            }&rem av >
echo(        }&rem aw >
echo(        if ^($isNtfs -and $Level -eq 'mid'^) {&rem ax >
echo(            return [pscustomobject]@{&rem ay >
echo(                Action       = 'chkdsk'&rem az >
echo(                Arguments    = @^('/spotfix'^)&rem ba >
echo(                PromptReboot = $true&rem bb >
echo(                Message      = 'Offline spot fix of problems found by the scan.'&rem bc >
echo(            }&rem bd >
echo(        }&rem be >
echo(        return [pscustomobject]@{&rem bf >
echo(            Action       = 'done'&rem bg >
echo(            Arguments    = @^(^)&rem bh >
echo(            PromptReboot = $false&rem bi >
echo(            Message      = ^"No further chkdsk action for exit code $ScanExit.^"&rem bj >
echo(        }&rem bk >
echo(    }&rem bl >
echo(    if ^($isNtfs -and ^($Level -eq 'quick' -or $Level -eq 'mid'^)^) {&rem bm >
echo(        return [pscustomobject]@{&rem bn >
echo(            Action       = 'chkdsk'&rem bo >
echo(            Arguments    = @^('/scan'^)&rem bp >
echo(            PromptReboot = $false&rem bq >
echo(            Message      = 'Online NTFS scan.'&rem br >
echo(        }&rem bs >
echo(    }&rem bt >
echo(    if ^($isNtfs -and $Level -eq 'max'^) {&rem bu >
echo(        $arguments = if ^($BadClusters^) { @^('/b', '/x'^) } else { @^('/r', '/x'^) }&rem bv >
echo(        $message = if ^($BadClusters^) { 'NTFS bad-cluster re-evaluation.' } else { 'NTFS surface repair.' }&rem bw >
echo(        return [pscustomobject]@{&rem bx >
echo(            Action       = 'chkdsk'&rem by >
echo(            Arguments    = $arguments&rem bz >
echo(            PromptReboot = $true&rem ca >
echo(            Message      = $message&rem cb >
echo(        }&rem cc >
echo(    }&rem cd >
echo(    if ^($isFat -and $Level -eq 'quick'^) {&rem ce >
echo(        return [pscustomobject]@{&rem cf >
echo(            Action       = 'chkdsk'&rem cg >
echo(            Arguments    = @^(^)&rem ch >
echo(            PromptReboot = $false&rem ci >
echo(            Message      = 'Read-only FAT check.'&rem cj >
echo(        }&rem ck >
echo(    }&rem cl >
echo(    if ^($isFat -and $Level -eq 'mid'^) {&rem cm >
echo(        return [pscustomobject]@{&rem cn >
echo(            Action       = 'chkdsk'&rem co >
echo(            Arguments    = @^('/f', '/x'^)&rem cp >
echo(            PromptReboot = $true&rem cq >
echo(            Message      = 'FAT repair.'&rem cr >
echo(        }&rem cs >
echo(    }&rem ct >
echo(    return [pscustomobject]@{&rem cu >
echo(        Action       = 'chkdsk'&rem cv >
echo(        Arguments    = @^('/r', '/x'^)&rem cw >
echo(        PromptReboot = $true&rem cx >
echo(        Message      = 'FAT surface repair.'&rem cy >
echo(    }&rem cz >
echo(}&rem da >
echo(&rem db >
echo(function Write-RescueLog {&rem dc >
echo(    param^([string]$Level, [string]$Message^)&rem dd >
echo(    $line = '{0} [{1}] {2}' -f ^(Get-Date -Format 'yyyy-MM-dd HH:mm:ss'^), $Level, $Message&rem de >
echo(    Write-Host $line&rem df >
echo(    if ^($script:RescueLog^) {&rem dg >
echo(        Add-Content -LiteralPath $script:RescueLog -Value $line -Encoding UTF8&rem dh >
echo(    }&rem di >
echo(}&rem dj >
echo(&rem dk >
echo(function Confirm-Repair {&rem dl >
echo(    param^([Parameter^(Mandatory^)][string]$Prompt^)&rem dm >
echo(    try {&rem dn >
echo(        if ^([Console]::IsInputRedirected^) {&rem do >
echo(            return $false&rem dp >
echo(        }&rem dq >
echo(    }&rem dr >
echo(    catch {&rem ds >
echo(        return $false&rem dt >
echo(    }&rem du >
echo(    $answer = Read-Host ^"$Prompt [Y/N]^"&rem dv >
echo(    return ^($answer -match '^^^(?i:y^(es^)?^)$'^)&rem dw >
echo(}&rem dx >
echo(&rem dy >
echo(function Invoke-Chkdsk {&rem dz >
echo(    param^(&rem ea >
echo(        [Parameter^(Mandatory^)][string[]]$Arguments,&rem eb >
echo(        [switch]$AnswerYes&rem ec >
echo(    ^)&rem ed >
echo(    $chkdsk = Join-Path $env:SystemRoot 'System32\chkdsk.exe'&rem ee >
echo(    $yesFile = $null&rem ef >
echo(    try {&rem eg >
echo(        $start = @{&rem eh >
echo(            FilePath     = $chkdsk&rem ei >
echo(            ArgumentList = $Arguments&rem ej >
echo(            Wait         = $true&rem ek >
echo(            PassThru     = $true&rem el >
echo(            NoNewWindow  = $true&rem em >
echo(        }&rem en >
echo(        if ^($AnswerYes^) {&rem eo >
echo(            $yesFile = Join-Path $env:TEMP ^('windowsrescue_chkdsk_yes_{0}.txt' -f [guid]::NewGuid^(^).ToString^('N'^)^)&rem ep >
echo(            [IO.File]::WriteAllText^($yesFile, ^"Y`r`n^"^)&rem eq >
echo(            $start['RedirectStandardInput'] = $yesFile&rem er >
echo(        }&rem es >
echo(        Write-RescueLog -Level 'INFO' -Message ^(^"Running chkdsk {0}^" -f ^($Arguments -join ' '^)^)&rem et >
echo(        $process = Start-Process @start&rem eu >
echo(        return [int]$process.ExitCode&rem ev >
echo(    }&rem ew >
echo(    finally {&rem ex >
echo(        if ^($yesFile -and ^(Test-Path -LiteralPath $yesFile^)^) {&rem ey >
echo(            Remove-Item -LiteralPath $yesFile -Force -ErrorAction SilentlyContinue&rem ez >
echo(        }&rem fa >
echo(    }&rem fb >
echo(}&rem fc >
echo(&rem fd >
echo(function Invoke-DriveRepair {&rem fe >
echo(    $dir = Join-Path $env:SystemRoot 'Logs\WindowsRescue'&rem ff >
echo(    if ^(-not ^(Test-Path -LiteralPath $dir^)^) {&rem fg >
echo(        New-Item -ItemType Directory -Path $dir -Force ^| Out-Null&rem fh >
echo(    }&rem fi >
echo(    $script:RescueLog = Join-Path $dir ^('drive_{0}_{1}.log' -f $Level, ^(Get-Date -Format 'yyyyMMdd_HHmmss'^)^)&rem fj >
echo(    $letter = $env:SystemDrive.TrimEnd^(':'^)&rem fk >
echo(    if ^($letter.Length -ne 1^) {&rem fl >
echo(        Write-RescueLog -Level 'ERROR' -Message ^"System drive $^($env:SystemDrive^) is not a drive letter.^"&rem fm >
echo(        return 1&rem fn >
echo(    }&rem fo >
echo(    $volume = Get-Volume -DriveLetter $letter -ErrorAction Stop&rem fp >
echo(    $fileSystem = [string]$volume.FileSystem&rem fq >
echo(    Write-RescueLog -Level 'INFO' -Message ^"Level $Level on $^($env:SystemDrive^) file system $fileSystem.^"&rem fr >
echo(    $badClusters = $false&rem fs >
echo(    if ^($Level -eq 'max' -and $fileSystem.ToUpperInvariant^(^) -eq 'NTFS'^) {&rem ft >
echo(        $badClusters = Confirm-Repair 'Also re-evaluate bad clusters with chkdsk /b? It repeats the long surface scan'&rem fu >
echo(    }&rem fv >
echo(    $plan = Get-DriveRepairPlan -FileSystem $fileSystem -Level $Level -BadClusters $badClusters&rem fw >
echo(    if ^($plan.Action -eq 'unsupported'^) {&rem fx >
echo(        Write-RescueLog -Level 'ERROR' -Message $plan.Message&rem fy >
echo(        return 1&rem fz >
echo(    }&rem ga >
echo(    if ^(-not $plan.PromptReboot^) {&rem gb >
echo(        $exitCode = Invoke-Chkdsk -Arguments ^(@^($env:SystemDrive^) + @^($plan.Arguments^)^)&rem gc >
echo(        Write-RescueLog -Level 'INFO' -Message ^"chkdsk exit code $exitCode. $^($plan.Message^)^"&rem gd >
echo(        $follow = Get-DriveRepairPlan -FileSystem $fileSystem -Level $Level -ScanExit $exitCode&rem ge >
echo(        Write-RescueLog -Level 'INFO' -Message $follow.Message&rem gf >
echo(        if ^($follow.Action -ne 'chkdsk'^) {&rem gg >
echo(            if ^($exitCode -eq 0 -or $exitCode -eq 1^) { return 0 }&rem gh >
echo(            return $exitCode&rem gi >
echo(        }&rem gj >
echo(        $plan = $follow&rem gk >
echo(    }&rem gl >
echo(    $agreed = Confirm-Repair 'Schedule this offline repair and restart in 60 seconds? shutdown /a cancels the restart'&rem gm >
echo(    if ^(-not $agreed^) {&rem gn >
echo(        Write-RescueLog -Level 'INFO' -Message 'Offline repair was not scheduled.'&rem go >
echo(        try {&rem gp >
echo(            if ^([Console]::IsInputRedirected^) { return 2 }&rem gq >
echo(        }&rem gr >
echo(        catch {&rem gs >
echo(            return 2&rem gt >
echo(        }&rem gu >
echo(        return 0&rem gv >
echo(    }&rem gw >
echo(    $offlineExit = Invoke-Chkdsk -Arguments ^(@^($env:SystemDrive^) + @^($plan.Arguments^)^) -AnswerYes&rem gx >
echo(    Write-RescueLog -Level 'INFO' -Message ^"Offline chkdsk exit code $offlineExit.^"&rem gy >
echo(    if ^($offlineExit -ne 0 -and $offlineExit -ne 1^) {&rem gz >
echo(        Write-RescueLog -Level 'ERROR' -Message 'The offline repair was not scheduled. The PC will not restart.'&rem ha >
echo(        return $offlineExit&rem hb >
echo(    }&rem hc >
echo(    Write-RescueLog -Level 'INFO' -Message 'Restarting in 60 seconds. Run shutdown /a to cancel.'&rem hd >
echo(    $shutdown = Join-Path $env:SystemRoot 'System32\shutdown.exe'&rem he >
echo(    $reboot = Start-Process -FilePath $shutdown -ArgumentList @^(&rem hf >
echo(        '/r', '/t', '60', '/c', 'WindowsRescue scheduled a disk repair. Run shutdown /a to cancel.'&rem hg >
echo(    ^) -Wait -PassThru -NoNewWindow&rem hh >
echo(    if ^($reboot.ExitCode -ne 0^) {&rem hi >
echo(        Write-RescueLog -Level 'ERROR' -Message ^(^"shutdown failed with exit code {0}.^" -f $reboot.ExitCode^)&rem hj >
echo(        return [int]$reboot.ExitCode&rem hk >
echo(    }&rem hl >
echo(    return 0&rem hm >
echo(}&rem hn >
echo(&rem ho >
echo(if ^($MyInvocation.InvocationName -ne '.'^) {&rem hp >
echo(    try {&rem hq >
echo(        $code = Invoke-DriveRepair&rem hr >
echo(    }&rem hs >
echo(    catch {&rem ht >
echo(        Write-Host ^(^"ERROR: {0}^" -f $_.Exception.Message^)&rem hu >
echo(        $code = 1&rem hv >
echo(    }&rem hw >
echo(    exit $code&rem hx >
echo(}&rem hy >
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

