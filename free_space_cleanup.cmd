@echo off
rem Purpose: run selected Disk Cleanup handlers on all drives; max also cleans default Temp folders.
setlocal EnableExtensions DisableDelayedExpansion
set "ERRORLEVEL="
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" || exit /b 1
set "WR_LEVEL=mid"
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
echo Dry run %WR_LEVEL%: run selected Disk Cleanup handlers on all drives; max also cleans default Temp folders. No changes or restart requested.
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
echo(    [ValidateSet^('mid', 'max'^)]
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
echo(    Write-Host ^"Dry run: $Level cleanup profile across all drives. Max also cleans the default user and Windows Temp directories. No registry or file changes.^"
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
echo(    'D3D Shader Cache',
echo(    'Delivery Optimization Files',
echo(    'Diagnostic Data Viewer database files',
echo(    'Downloaded Program Files',
echo(    'Internet Cache Files',
echo(    'Language Pack',
echo(    'Old ChkDsk Files',
echo(    'Recycle Bin',
echo(    'RetailDemo Offline Content',
echo(    'Service Pack Cleanup',
echo(    'Setup Log Files',
echo(    'System error memory dump files',
echo(    'System error minidump files',
echo(    'Temporary Files',
echo(    'Temporary Setup Files',
echo(    'Temporary Sync Files',
echo(    'Thumbnail Cache',
echo(    'Update Cleanup',
echo(    'Windows Defender',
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
echo(    try {
echo(        foreach ^($handler in $handlers^) {
echo(            if ^($handler.PSChildName -notin $Categories^) { continue }
echo(            New-ItemProperty -LiteralPath $handler.PSPath -Name $flag -PropertyType DWord -Value 2 -ErrorAction Stop ^| Out-Null
echo(            $written.Add^($handler.PSPath^)
echo(        }
echo(        if ^(-not $written.Count^) { throw 'No configured Disk Cleanup handlers are installed.' }
echo(        Write-RescueLog -LevelName 'INFO' -Message ^"Running $flag across all drives ^($^($written.Count^) handlers^).^"
echo(        $cleanmgr = Join-Path ^([Environment]::SystemDirectory^) 'cleanmgr.exe'
echo(        $process = Start-Process -FilePath $cleanmgr -ArgumentList ^"/sagerun:$profileNumber^" -Wait -PassThru -NoNewWindow
echo(        return [int]$process.ExitCode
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
echo(function Invoke-SelectedCleanup {
echo(    param^([string]$Level, [string]$Base, [string[]]$Categories, [string]$TempPath = $env:TEMP, [string]$TmpPath = $env:TMP^)
echo(    $userTemp = Join-Path ^([Environment]::GetFolderPath^('UserProfile'^)^) 'AppData\Local\Temp'
echo(    $systemTemp = Join-Path ^([IO.Directory]::GetParent^([Environment]::SystemDirectory^).FullName^) 'Temp'
echo(    $defaultTemp = $TempPath -and $TempPath.TrimEnd^('\'^) -eq $userTemp
echo(    $defaultTmp = $TmpPath -and $TmpPath.TrimEnd^('\'^) -eq $userTemp
echo(    if ^(-not ^($defaultTemp -and $defaultTmp^)^) {
echo(        # The installed handler may expand either variable, independently
echo(        # of the explicit max-mode walker. Avoid registering it in this run.
echo(        $categories = @^($categories ^| Where-Object { $_ -ne 'Temporary Files' }^)
echo(        Write-RescueLog -LevelName 'WARN' -Message 'Skipping Temporary Files handler because TEMP or TMP is non-default.'
echo(    }
echo(    $code = Invoke-CleanupProfile -Base $base -Categories $categories
echo(    if ^($code -ne 0^) { throw ^"Disk Cleanup failed with exit code $code.^" }
echo(    if ^($Level -eq 'max'^) {
echo(        $roots = @^($systemTemp^)
echo(        if ^($defaultTemp^) { $roots += $userTemp }
echo(        else { Write-RescueLog -LevelName 'WARN' -Message ^"Skipping non-default user TEMP: $TempPath^" }
echo(        if ^(^(Invoke-TempRootCleanup $roots^) -ne 0^) { throw 'One or more Temp entries could not be removed.' }
echo(    }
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
