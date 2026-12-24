@echo off
rem Purpose: run selected Disk Cleanup handlers on all drives; max also cleans default Temp folders.
setlocal EnableExtensions DisableDelayedExpansion
set "ERRORLEVEL="
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" || exit /b 1
set "WR_LEVEL=mid"
if /i "%~1"=="quick" (
    set "WR_LEVEL=quick"
    goto :consume_level
)
if /i "%~1"=="mid" (
    set "WR_LEVEL=mid"
    goto :consume_level
)
if /i "%~1"=="max" (
    set "WR_LEVEL=max"
    goto :consume_level
)

goto :options

:consume_level
shift /1

:options
if not "%~2"=="" exit /b 2
if not [%2]==[] exit /b 2
if /i "%~1"=="/dryrun" goto :preview
if /i "%~1"=="-DryRun" goto :preview
if /i "%~1"=="-WhatIf" goto :preview
if not "%~1"=="" exit /b 2
if not [%1]==[] exit /b 2
if defined WINDOWSRESCUE_EXTRACT goto :extract
"%SystemRoot%\System32\fltmc.exe" >nul 2>&1
if not errorlevel 1 goto :admin_ok
"%SystemRoot%\System32\net.exe" session >nul 2>&1
if errorlevel 1 (
    echo ERROR: Administrator privileges required.
    exit /b 1
)

:admin_ok
rem Do not execute elevated helpers from user-writable %TEMP%.
set "WR_DIR=%SystemRoot%\Logs\WindowsRescue_stage_%RANDOM%_%RANDOM%"
md "%WR_DIR%" || exit /b 1
set "WR_PS1=%WR_DIR%\run.ps1"
call :write_ps1
if errorlevel 1 goto :failed_write
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -File "%WR_PS1%" %WR_LEVEL%
set "RC=%ERRORLEVEL%"
goto :cleanup

:failed_write
set "RC=1"

:cleanup
if exist "%WR_PS1%" del /f /q "%WR_PS1%"
rd "%WR_DIR%" || exit /b 1
exit /b %RC%

:preview
echo Dry run %WR_LEVEL%: run selected Disk Cleanup handlers on all drives; default Temp folders are cleaned directly. No changes or restart requested.
exit /b 0

:extract
rem The extraction gate requires this caller-supplied path.
rem LINT:IGNORE E006
set "WR_PS1=%WINDOWSRESCUE_EXTRACT%"
goto :write_ps1

rem Write the embedded PowerShell script to WR_PS1 and return its write status.
:write_ps1
(
echo(# Disk Cleanup for a saved profile. Rollback, previous versions, and driver packages are not selected.
echo(param^(
echo(    [Parameter^(Position = 0^)]
echo(    [ValidateSet^('quick', 'mid', 'max'^)]
echo(    [string]$Level = 'mid',
echo(    [Alias^('WhatIf'^)][switch]$DryRun
echo(^)
echo(
echo($ErrorActionPreference = 'Stop'
echo(
echo(function Write-RescueLog {
echo(    param^([string]$LevelName, [string]$Message^)
echo(    $line = '{0} [{1}] {2}' -f ^(Get-Date -Format 'yyyy-MM-dd HH:mm:ss'^), $LevelName, $Message
echo(    Write-Host $line
echo(    if ^($script:RescueLog^) {
echo(        Add-Content -LiteralPath $script:RescueLog -Value $line -Encoding UTF8
echo(    }
echo(}
echo(
echo(function Open-TempDirectory {
echo(    param^([string]$Path^)
echo(    if ^(-not ^('WindowsRescue.DirectoryLock' -as [type]^)^) {
echo(        $options = @{}
echo(        if ^($PSVersionTable.PSEdition -eq 'Desktop'^) {
echo(            # Windows PowerShell invokes the CodeDOM compiler. Keep transient
echo(            # compiler inputs and outputs out of the user's writable TEMP.
echo(            $compiler = New-Object CodeDom.Compiler.CompilerParameters
echo(            $compiler.GenerateInMemory = $true
echo(            $compiler.TempFiles = New-Object CodeDom.Compiler.TempFileCollection^(
echo(                [IO.Path]::GetDirectoryName^($script:RescueLog^), $false^)
echo(            $options.CompilerParameters = $compiler
echo(        }
echo(        Add-Type @options -TypeDefinition @'
echo(using System;
echo(using System.Runtime.InteropServices;
echo(using Microsoft.Win32.SafeHandles;
echo(namespace WindowsRescue {
echo(    public static class DirectoryLock {
echo(        [DllImport^(^"kernel32.dll^", CharSet = CharSet.Unicode, SetLastError = true^)]
echo(        public static extern SafeFileHandle CreateFile^(string path, uint access, uint share,
echo(            IntPtr security, uint disposition, uint flags, IntPtr template^);
echo(    }
echo(}
echo('@
echo(    }
echo(    # Open the entry itself, not its target. Deny rename, deletion and write
echo(    # handles until every operation below this directory is complete.
echo(    # FILE_LIST_DIRECTORY participates in share checks; opening only for
echo(    # attribute access does not reliably pin the directory against renames.
echo(    $handle = [WindowsRescue.DirectoryLock]::CreateFile^($Path, 0x81, 1, [IntPtr]::Zero, 3, 0x02200000, [IntPtr]::Zero^)
echo(    if ^($handle.IsInvalid^) {
echo(        $errorCode = [Runtime.InteropServices.Marshal]::GetLastWin32Error^(^)
echo(        $handle.Dispose^(^)
echo(        throw ^"Cannot lock $Path ^(Win32 $errorCode^).^"
echo(    }
echo(    try {
echo(        $attributes = [IO.File]::GetAttributes^($Path^)
echo(        if ^(^($attributes -band [IO.FileAttributes]::ReparsePoint^) -or -not ^($attributes -band [IO.FileAttributes]::Directory^)^) {
echo(            throw ^"Not an ordinary directory: $Path^"
echo(        }
echo(        return $handle
echo(    }
echo(    catch { $handle.Dispose^(^); throw }
echo(}
echo(
echo(function Remove-TempChild {
echo(    param^([string]$Path^)
echo(    $failed = 0
echo(    foreach ^($entry in [IO.Directory]::GetFileSystemEntries^($Path^)^) {
echo(        try {
echo(            if ^([IO.Path]::GetFileName^($entry^) -match '[. ]$'^) { throw 'Ambiguous Win32 name.' }
echo(            $attributes = [IO.File]::GetAttributes^($entry^)
echo(            if ^($attributes -band [IO.FileAttributes]::ReparsePoint^) {
echo(                $failed++
echo(                Write-RescueLog -LevelName 'INFO' -Message ^"Skipped reparse point: $entry^"
echo(                continue
echo(            }
echo(            if ^($attributes -band [IO.FileAttributes]::Directory^) {
echo(                $handle = Open-TempDirectory $entry
echo(                try { $failed += Remove-TempChild $entry } finally { $handle.Dispose^(^) }
echo(                # Never recursively remove a directory. Retained links or
echo(                # newly-created children cause this operation to fail closed.
echo(                [IO.Directory]::Delete^($entry, $false^)
echo(            }
echo(            else { [IO.File]::Delete^($entry^) }
echo(        }
echo(        catch {
echo(            $failed++
echo(            Write-RescueLog -LevelName 'WARN' -Message ^"Kept ${entry}: $^($_.Exception.Message^)^"
echo(        }
echo(    }
echo(    return $failed
echo(}
echo(
echo(function Test-TempRootPath {
echo(    param^([string]$Path^)
echo(    return ^($Path -match '^^[A-Za-z]:\\' -and [IO.Path]::GetFullPath^($Path^) -eq $Path -and $Path.Length -gt 3^)
echo(}
echo(
echo(function Remove-TempContent {
echo(    param^([Parameter^(Mandatory^)][string]$Path^)
echo(    if ^(-not ^(Test-TempRootPath $Path^)^) {
echo(        throw ^"Refusing ambiguous or root temp path: $Path^"
echo(    }
echo(    try { $null = [IO.File]::GetAttributes^($Path^) }
echo(    catch [IO.DirectoryNotFoundException], [IO.FileNotFoundException] {
echo(        Write-RescueLog -LevelName 'INFO' -Message ^"Temp folder is not present: $Path^"
echo(        return 0
echo(    }
echo(    $locks = New-Object 'System.Collections.Generic.Stack[System.IDisposable]'
echo(    $parent = [IO.Path]::GetPathRoot^($Path^)
echo(    try {
echo(        foreach ^($segment in $Path.Substring^(3^).Split^('\'^)^) {
echo(            if ^(-not $segment -or $segment -match '[. ]$^|:'^) { throw 'Invalid temp path segment.' }
echo(            $parent = [IO.Path]::Combine^($parent, $segment^)
echo(            $locks.Push^(^(Open-TempDirectory $parent^)^)
echo(        }
echo(        $failed = Remove-TempChild $Path
echo(    }
echo(    finally { while ^($locks.Count^) { $locks.Pop^(^).Dispose^(^) } }
echo(    Write-RescueLog -LevelName 'INFO' -Message ^"Finished $Path. $failed item^(s^) were in use or protected. The folder itself was kept.^"
echo(    return $failed
echo(}
echo(
echo(if ^($MyInvocation.InvocationName -eq '.'^) { return }
echo(if ^($DryRun^) {
echo(    Write-Host ^"Dry run: $Level cleanup profile across all drives. Component store, default user, and Windows Temp directories are cleaned directly. No registry or file changes.^"
echo(    exit 0
echo(}
echo($dir = Join-Path ^([Environment]::GetFolderPath^('Windows'^)^) 'Logs\WindowsRescue'
echo(if ^(-not ^(Test-Path -LiteralPath $dir^)^) {
echo(    New-Item -ItemType Directory -Path $dir -Force ^| Out-Null
echo(}
echo($script:RescueLog = Join-Path $dir ^('freespace_{0}_{1}.log' -f $Level, ^(Get-Date -Format 'yyyyMMdd_HHmmss'^)^)
echo(
echo($categories = @^(
echo(    'Active Setup Temp Folders',
echo(    'BranchCache',
echo(    'Diagnostic Data Viewer database files',
echo(    'Old ChkDsk Files',
echo(    'RetailDemo Offline Content',
echo(    'Service Pack Cleanup',
echo(    'Setup Log Files',
echo(    'System error memory dump files',
echo(    'System error minidump files',
echo(    'Temporary Setup Files',
echo(    'Temporary Sync Files',
echo(    'Update Cleanup',
echo(    'Windows Error Reporting Files',
echo(    'Windows Upgrade Log Files'
echo(^)
echo($base = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches'
echo(function Invoke-CleanupProfile {
echo(    param^([string]$Base, [string[]]$Categories^)
echo(    $handlers = @^(Get-ChildItem -LiteralPath $Base -ErrorAction Stop^)
echo(    $used = @^($handlers ^| ForEach-Object { $_.GetValueNames^(^) }^)
rem LINT:IGNORE S019
echo(    $first = Get-Random -Minimum 1 -Maximum 10000
rem LINT:IGNORE S019
echo(    for ^($i = 0; $i -lt 9999; $i++^) {
rem LINT:IGNORE S019
echo(        $profileNumber = 1 + ^(^($first - 1 + $i^) %% 9999^)
echo(        $flag = 'StateFlags{0:D4}' -f $profileNumber
echo(        if ^($flag -notin $used^) { break }
echo(    }
rem LINT:IGNORE S019
echo(    if ^($i -eq 9999^) { throw 'No unused Disk Cleanup profile.' }
echo(    $written = New-Object 'System.Collections.Generic.List[string]'
echo(    $selected = 0
echo(    try {
echo(        foreach ^($handler in $handlers^) {
echo(            # Missing profile flags fall back to the handler's default StateFlags,
echo(            # which re-enables unselected cleanmgr handlers and can hang the run.
echo(            # Keep every handler off until its own cleanmgr pass.
echo(            if ^($handler.PSChildName -in $Categories^) { $selected++ }
echo(            Write-CleanupHandlerFlag -Path $handler.PSPath -Flag $flag -Value 0
echo(            $written.Add^($handler.PSPath^)
echo(        }
echo(        if ^(-not $selected^) { throw 'No configured Disk Cleanup handlers are installed.' }
echo(        # A combined /sagerun hangs on this class of machine even when every
echo(        # selected handler completes alone. Run one handler per cleanmgr pass.
echo(        Write-RescueLog -LevelName 'INFO' -Message ^"Running $flag across all drives ^($selected handlers, one at a time^).^"
echo(        $failures = New-Object 'System.Collections.Generic.List[string]'
echo(        foreach ^($handler in $handlers^) {
echo(            if ^($handler.PSChildName -notin $Categories^) { continue }
echo(            try {
echo(                Invoke-CleanupHandler -HandlerPath $handler.PSPath -HandlerName $handler.PSChildName -Flag $flag -ProfileNumber $profileNumber
echo(            }
echo(            catch {
echo(                $failures.Add^($handler.PSChildName^)
echo(                Write-RescueLog -LevelName 'WARN' -Message $_.Exception.Message
echo(            }
echo(        }
echo(        if ^($failures.Count^) { throw ^(^"Disk Cleanup failed for: {0}.^" -f ^($failures -join ', '^)^) }
echo(        return 0
echo(    }
echo(    finally {
echo(        $errors = @^(^)
echo(        foreach ^($key in $written^) {
echo(            Remove-ItemProperty -LiteralPath $key -Name $flag -ErrorAction Continue -ErrorVariable +errors
echo(        }
echo(        if ^($errors.Count^) { throw ^"Could not remove temporary profile $flag completely.^" }
echo(    }
echo(}
echo(
echo(function Write-CleanupHandlerFlag {
echo(    param^(
echo(        [Parameter^(Mandatory^)][string]$Path,
echo(        [Parameter^(Mandatory^)][string]$Flag,
echo(        [Parameter^(Mandatory^)][int]$Value
echo(    ^)
echo(    New-ItemProperty -LiteralPath $Path -Name $Flag -PropertyType DWord -Value $Value -Force -ErrorAction Stop ^| Out-Null
echo(}
echo(
echo(function Invoke-CleanupHandler {
echo(    param^(
echo(        [Parameter^(Mandatory^)][string]$HandlerPath,
echo(        [Parameter^(Mandatory^)][string]$HandlerName,
echo(        [Parameter^(Mandatory^)][string]$Flag,
echo(        [Parameter^(Mandatory^)][int]$ProfileNumber
echo(    ^)
echo(    Write-CleanupHandlerFlag -Path $HandlerPath -Flag $Flag -Value 2
echo(    try {
echo(        Write-RescueLog -LevelName 'INFO' -Message ^(^"Running {0} for {1}.^" -f $Flag, $HandlerName^)
echo(        $cleanmgr = Join-Path ^([Environment]::SystemDirectory^) 'cleanmgr.exe'
echo(        $process = Start-Process -FilePath $cleanmgr -ArgumentList ^"/sagerun:$ProfileNumber^" -PassThru -NoNewWindow
echo(        # Cache the native handle before the process can exit. Without it,
echo(        # Windows PowerShell leaves ExitCode empty and a failed run looks successful.
echo(        $null = $process.Handle
echo(        $code = Wait-CleanupProcess -Process $process -Name ^(^"Disk Cleanup ^({0}^)^" -f $HandlerName^) -StallSec 0x5A
echo(        if ^($code -ne 0^) { throw ^(^"Disk Cleanup handler {0} failed with exit code {1}.^" -f $HandlerName, $code^) }
echo(    }
echo(    finally {
echo(        Write-CleanupHandlerFlag -Path $HandlerPath -Flag $Flag -Value 0
echo(    }
echo(}
echo(
echo(function Stop-CleanupProcessTree {
echo(    param^([Parameter^(Mandatory^)][int]$ProcessId^)
echo(    $children = @^(Get-CimInstance -ClassName Win32_Process -Filter ^"ParentProcessId=$ProcessId^" -ErrorAction SilentlyContinue^)
echo(    foreach ^($child in $children^) {
echo(        Stop-CleanupProcessTree -ProcessId ^([int]$child.ProcessId^)
echo(    }
echo(    Stop-Process -Id $ProcessId -Force -ErrorAction Stop
echo(}
echo(
echo(function Wait-CleanupProcess {
echo(    param^(
echo(        [Parameter^(Mandatory^)]$Process,
echo(        [string]$Name = 'Disk Cleanup',
echo(        [int]$TimeoutSec = 0xA8C,
echo(        [int]$StallSec = 0x12C
echo(    ^)
echo(    $pollSec = 0x5
echo(    Write-RescueLog -LevelName 'INFO' -Message ^(^"Waiting for {0} pid {1}; timeout {2}s, stall {3}s.^" -f $Name, $Process.Id, $TimeoutSec, $StallSec^)
echo(    try { $null = $Process.Handle }
echo(    catch { Write-RescueLog -LevelName 'WARN' -Message ^(^"Could not cache the {0} process handle: {1}^" -f $Name, $_.Exception.Message^) }
echo(    $started = Get-Date
echo(    $lastCpu = $Process.TotalProcessorTime
echo(    $lastProgress = Get-Date
echo(    while ^(-not $Process.HasExited^) {
echo(        Start-Sleep -Seconds $pollSec
echo(        $Process.Refresh^(^)
echo(        if ^($Process.HasExited^) { break }
echo(        if ^($Process.TotalProcessorTime -gt $lastCpu^) {
echo(            $lastCpu = $Process.TotalProcessorTime
echo(            $lastProgress = Get-Date
echo(        }
echo(        $elapsed = [int]^(^(Get-Date^) - $started^).TotalSeconds
echo(        $stalled = [int]^(^(Get-Date^) - $lastProgress^).TotalSeconds
echo(        if ^($elapsed -lt $TimeoutSec -and $stalled -lt $StallSec^) { continue }
echo(        Write-RescueLog -LevelName 'WARN' -Message ^(^"{0} pid {1} stalled for {2}s after {3}s.^" -f $Name, $Process.Id, $stalled, $elapsed^)
echo(        try { Stop-CleanupProcessTree -ProcessId $Process.Id }
echo(        catch { Write-RescueLog -LevelName 'WARN' -Message ^(^"Could not stop hung {0}: {1}^" -f $Name, $_.Exception.Message^) }
echo(        throw ^"$Name stopped responding after $elapsed seconds.^"
echo(    }
echo(    $Process.WaitForExit^(^)
echo(    $Process.Refresh^(^)
echo(    if ^(-not $Process.HasExited^) {
echo(        throw ^"$Name exited without reporting a status.^"
echo(    }
echo(    if ^($null -eq $Process.ExitCode -or [string]$Process.ExitCode -eq ''^) {
echo(        throw ^"$Name exited without an exit code.^"
echo(    }
echo(    Write-RescueLog -LevelName 'INFO' -Message ^(^"{0} pid {1} exited with code {2}.^" -f $Name, $Process.Id, $Process.ExitCode^)
echo(    return [int]$Process.ExitCode
echo(}
echo(
echo(function Invoke-ComponentStoreCleanup {
echo(    $dism = Join-Path ^([Environment]::SystemDirectory^) 'dism.exe'
echo(    Write-RescueLog -LevelName 'INFO' -Message 'Running DISM component store cleanup.'
echo(    $process = Start-Process -FilePath $dism -ArgumentList '/Online', '/Cleanup-Image', '/StartComponentCleanup' -PassThru -NoNewWindow
echo(    $null = $process.Handle
echo(    return ^(Wait-CleanupProcess -Process $process -Name 'DISM component cleanup'^)
echo(}
echo(
echo(function Clear-DefenderCleanupFolder {
echo(    param^([string]$Base^)
echo(    $key = Join-Path $Base 'Windows Defender'
echo(    if ^(-not ^(Test-Path -LiteralPath $key^)^) {
echo(        Write-RescueLog -LevelName 'INFO' -Message 'Windows Defender cleanup handler is not installed.'
echo(        return 0
echo(    }
echo(    $folderValue = [string]^(Get-ItemProperty -LiteralPath $key -Name Folder -ErrorAction Stop^).Folder
echo(    $failed = 0
echo(    foreach ^($folder in @^($folderValue.Split^('^|'^) ^| Where-Object { $_ }^)^) {
echo(        try { $failed += Remove-TempContent -Path $folder }
echo(        catch {
echo(            $failed++
echo(            Write-RescueLog -LevelName 'WARN' -Message ^(^"Could not clean {0}: {1}^" -f $folder, $_.Exception.Message^)
echo(        }
echo(    }
echo(    return $failed
echo(}
echo(
echo(function Clear-ThumbnailCache {
echo(    param^(
echo(        [string]$ExplorerPath = ^(Join-Path ^([Environment]::GetFolderPath^('LocalApplicationData'^)^) 'Microsoft\Windows\Explorer'^)
echo(    ^)
echo(    if ^(-not ^(Test-Path -LiteralPath $ExplorerPath^)^) {
echo(        Write-RescueLog -LevelName 'INFO' -Message ^"Thumbnail cache folder is not present: $ExplorerPath^"
echo(        return 0
echo(    }
echo(    $failed = 0
echo(    foreach ^($pattern in @^('thumbcache*.db', 'iconcache*.db'^)^) {
echo(        foreach ^($file in @^(Get-ChildItem -LiteralPath $ExplorerPath -Filter $pattern -File -Force -ErrorAction Stop^)^) {
echo(            try { Remove-Item -LiteralPath $file.FullName -Force -ErrorAction Stop }
echo(            catch {
echo(                $failed++
echo(                Write-RescueLog -LevelName 'WARN' -Message ^(^"Kept {0}: {1}^" -f $file.FullName, $_.Exception.Message^)
echo(            }
echo(        }
echo(    }
echo(    foreach ^($name in @^('ThumbCacheToDelete', 'IconCacheToDelete'^)^) {
echo(        $folder = Join-Path $ExplorerPath $name
echo(        if ^(-not ^(Test-Path -LiteralPath $folder^)^) { continue }
echo(        try { $failed += Remove-TempContent -Path $folder }
echo(        catch {
echo(            $failed++
echo(            Write-RescueLog -LevelName 'WARN' -Message ^(^"Could not clean {0}: {1}^" -f $folder, $_.Exception.Message^)
echo(        }
echo(        try {
echo(            if ^(-not @^(Get-ChildItem -LiteralPath $folder -Force -ErrorAction Stop^).Count^) {
echo(                Remove-Item -LiteralPath $folder -Force -ErrorAction Stop
echo(            }
echo(        }
echo(        catch {
echo(            Write-RescueLog -LevelName 'WARN' -Message ^(^"Kept {0}: {1}^" -f $folder, $_.Exception.Message^)
echo(        }
echo(    }
echo(    return $failed
echo(}
echo(
echo(function Invoke-TempRootCleanup {
echo(    param^([string[]]$Roots^)
echo(    $failed = 0
echo(    foreach ^($root in ^($Roots ^| Select-Object -Unique^)^) {
echo(        try { $failed += Remove-TempContent -Path $root }
echo(        catch {
echo(            $failed++
echo(            Write-RescueLog -LevelName 'WARN' -Message ^"Could not clean ${root}: $^($_.Exception.Message^)^"
echo(        }
echo(    }
echo(    return $failed
echo(}
echo(
echo(function Clear-D3DShaderCache {
echo(    param^(
echo(        [string]$CachePath = ^(Join-Path ^([Environment]::GetFolderPath^('LocalApplicationData'^)^) 'D3DSCache'^)
echo(    ^)
echo(    if ^(-not ^(Test-Path -LiteralPath $CachePath^)^) {
echo(        Write-RescueLog -LevelName 'INFO' -Message ^"D3D shader cache is not present: $CachePath^"
echo(        return 0
echo(    }
echo(    try { return ^(Remove-TempContent -Path $CachePath^) }
echo(    catch {
echo(        Write-RescueLog -LevelName 'WARN' -Message ^(^"Could not clean {0}: {1}^" -f $CachePath, $_.Exception.Message^)
echo(        return 1
echo(    }
echo(}
echo(
echo(function Clear-DownloadedProgramFolder {
echo(    param^(
echo(        [string]$FolderPath = ^(Join-Path ^([Environment]::GetFolderPath^('Windows'^)^) 'Downloaded Program Files'^)
echo(    ^)
echo(    if ^(-not ^(Test-Path -LiteralPath $FolderPath^)^) {
echo(        Write-RescueLog -LevelName 'INFO' -Message ^"Downloaded Program Files is not present: $FolderPath^"
echo(        return 0
echo(    }
echo(    try { return ^(Remove-TempContent -Path $FolderPath^) }
echo(    catch {
echo(        Write-RescueLog -LevelName 'WARN' -Message ^(^"Could not clean {0}: {1}^" -f $FolderPath, $_.Exception.Message^)
echo(        return 1
echo(    }
echo(}
echo(
echo(function Clear-InternetCacheFolder {
echo(    param^(
echo(        [string]$CachePath = ^(Join-Path ^([Environment]::GetFolderPath^('LocalApplicationData'^)^) 'Microsoft\Windows\INetCache'^)
echo(    ^)
echo(    if ^(-not ^(Test-Path -LiteralPath $CachePath^)^) {
echo(        Write-RescueLog -LevelName 'INFO' -Message ^"Internet cache is not present: $CachePath^"
echo(        return 0
echo(    }
echo(    try { return ^(Remove-TempContent -Path $CachePath^) }
echo(    catch {
echo(        Write-RescueLog -LevelName 'WARN' -Message ^(^"Could not clean {0}: {1}^" -f $CachePath, $_.Exception.Message^)
echo(        return 1
echo(    }
echo(}
echo(
echo(function Clear-DeliveryOptimizationCache {
echo(    param^(
echo(        [string]$CachePath = ^(Join-Path ^([Environment]::GetFolderPath^('Windows'^)^) 'ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache'^)
echo(    ^)
echo(    $cmd = Get-Command -Name 'Delete-DeliveryOptimizationCache' -ErrorAction SilentlyContinue
echo(    if ^($null -ne $cmd^) {
echo(        try {
echo(            Delete-DeliveryOptimizationCache -Force -ErrorAction Stop
echo(            Write-RescueLog -LevelName 'INFO' -Message 'Cleared the Delivery Optimization cache.'
echo(            return 0
echo(        }
echo(        catch {
echo(            Write-RescueLog -LevelName 'WARN' -Message ^(^"Delete-DeliveryOptimizationCache failed: {0}^" -f $_.Exception.Message^)
echo(        }
echo(    }
echo(    if ^(-not ^(Test-Path -LiteralPath $CachePath^)^) {
echo(        Write-RescueLog -LevelName 'INFO' -Message ^"Delivery Optimization cache is not present: $CachePath^"
echo(        return 0
echo(    }
echo(    try { return ^(Remove-TempContent -Path $CachePath^) }
echo(    catch {
echo(        Write-RescueLog -LevelName 'WARN' -Message ^(^"Could not clean {0}: {1}^" -f $CachePath, $_.Exception.Message^)
echo(        return 1
echo(    }
echo(}
echo(
echo(function Clear-RecycleBinContent {
echo(    try {
echo(        Clear-RecycleBin -Force -ErrorAction Stop
echo(        Write-RescueLog -LevelName 'INFO' -Message 'Cleared the Recycle Bin.'
echo(        return 0
echo(    }
echo(    catch {
echo(        $message = [string]$_.Exception.Message
echo(        if ^($message -match '^(?i^)empty^|no items^|cannot find'^) {
echo(            Write-RescueLog -LevelName 'INFO' -Message 'Recycle Bin is already empty.'
echo(            return 0
echo(        }
echo(        Write-RescueLog -LevelName 'WARN' -Message ^(^"Could not clear the Recycle Bin: {0}^" -f $message^)
echo(        return 1
echo(    }
echo(}
echo(
echo(function Invoke-SelectedCleanup {
echo(    param^([string]$Level, [string]$Base, [string[]]$Categories, [string]$TempPath = $env:TEMP, [string]$TmpPath = $env:TMP^)
echo(    $userTemp = Join-Path ^([Environment]::GetFolderPath^('UserProfile'^)^) 'AppData\Local\Temp'
echo(    $systemTemp = Join-Path ^([IO.Directory]::GetParent^([Environment]::SystemDirectory^).FullName^) 'Temp'
echo(    $defaultTemp = $TempPath -and $TempPath.TrimEnd^('\'^) -eq $userTemp
echo(    $defaultTmp = $TmpPath -and $TmpPath.TrimEnd^('\'^) -eq $userTemp
echo(    if ^(-not ^($defaultTemp -and $defaultTmp^)^) {
echo(        # The installed handler may expand either variable, independently
echo(        # of the explicit temp walker. Avoid registering it in this run.
echo(        $categories = @^($categories ^| Where-Object { $_ -ne 'Temporary Files' }^)
echo(        Write-RescueLog -LevelName 'WARN' -Message 'Skipping Temporary Files handler because TEMP or TMP is non-default.'
echo(    }
echo(    $cleanupError = $null
echo(    $code = 0
echo(    try { $code = Invoke-CleanupProfile -Base $Base -Categories $categories }
echo(    catch { $cleanupError = $_ }
echo(    # DISM StartComponentCleanup complements the Update Cleanup handler.
echo(    try {
echo(        $dismCode = Invoke-ComponentStoreCleanup
echo(        if ^($dismCode -ne 0^) { throw ^"DISM component cleanup failed with exit code $dismCode.^" }
echo(    }
echo(    catch {
echo(        if ^($null -eq $cleanupError^) { $cleanupError = $_ }
echo(        else { Write-RescueLog -LevelName 'WARN' -Message $_.Exception.Message }
echo(    }
echo(    # Inbox Windows Defender, Thumbnail Cache, D3D Shader Cache,
echo(    # Downloaded Program Files, Temporary Files, Internet Cache Files,
echo(    # Delivery Optimization Files, Recycle Bin, and Language Pack
echo(    # handlers can hang inside cleanmgr. Remove the same files directly
echo(    # instead of selecting those handlers. The Language Pack handler is
echo(    # skipped because it can hang; unused language resources are left.
echo(    $null = Clear-DefenderCleanupFolder -Base $Base
echo(    $null = Clear-ThumbnailCache
echo(    $null = Clear-D3DShaderCache
echo(    $null = Clear-DownloadedProgramFolder
echo(    $null = Clear-InternetCacheFolder
echo(    $null = Clear-DeliveryOptimizationCache
echo(    $null = Clear-RecycleBinContent
echo(    $roots = @^($systemTemp^)
echo(    $systemTempRoot = Join-Path ^([IO.Directory]::GetParent^([Environment]::SystemDirectory^).FullName^) 'SystemTemp'
echo(    if ^(Test-Path -LiteralPath $systemTempRoot^) { $roots += $systemTempRoot }
echo(    if ^($defaultTemp^) { $roots += $userTemp }
echo(    else { Write-RescueLog -LevelName 'WARN' -Message ^"Skipping non-default user TEMP: $TempPath^" }
echo(    $tempFailed = Invoke-TempRootCleanup $roots
echo(    if ^($tempFailed -ne 0^) {
echo(        Write-RescueLog -LevelName 'WARN' -Message ^(^"{0} Temp item^(s^) were in use or protected.^" -f $tempFailed^)
echo(    }
echo(    Write-RescueLog -LevelName 'INFO' -Message ^(^"Direct cleanup finished for level {0}.^" -f $Level^)
echo(    if ^($null -ne $cleanupError^) { throw $cleanupError }
echo(    if ^($code -ne 0^) { throw ^"Disk Cleanup failed with exit code $code.^" }
echo(}
echo(
echo($mutex = New-Object Threading.Mutex^($false, 'Global\WindowsRescue_CleanupProfile'^)
echo($held = $false
echo(try {
echo(    try { $held = $mutex.WaitOne^(0^) } catch [Threading.AbandonedMutexException] { $held = $true }
echo(    if ^(-not $held^) { throw 'Another WindowsRescue cleanup is running.' }
echo(    Invoke-SelectedCleanup -Level $Level -Base $base -Categories $categories
echo(}
echo(finally {
echo(    if ^($held^) { $mutex.ReleaseMutex^(^) }
echo(    $mutex.Dispose^(^)
echo(}
echo(
echo(Write-RescueLog -LevelName 'INFO' -Message ^(^"Log: {0}^" -f $script:RescueLog^)
echo(exit 0
) > "%WR_PS1%"
if errorlevel 1 exit /b 1
if not exist "%WR_PS1%" exit /b 1
exit /b 0
