@echo off
rem Purpose: run selected Disk Cleanup handlers on all drives; max also cleans default Temp folders.
setlocal EnableExtensions DisableDelayedExpansion
set "ERRORLEVEL="
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" || exit /b 1
set "WR_SELF=%~f0"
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
call :resolve_powershell
if errorlevel 1 exit /b 1
call :stage_payload
if errorlevel 1 exit /b 1
call :extract_payload
if errorlevel 1 goto :failed_write
"%PSEXE%" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -File "%WR_PS1%" %WR_LEVEL%
set "RC=%ERRORLEVEL%"
goto :cleanup

:preview
echo Dry run %WR_LEVEL%: run selected Disk Cleanup handlers on all drives; default Temp folders are cleaned directly. No changes or restart requested.
exit /b 0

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
# Disk Cleanup for a saved profile. Rollback, previous versions, and driver packages are not selected.
param(
    [Parameter(Position = 0)]
    [ValidateSet('quick', 'mid', 'max')]
    [string]$Level = 'mid',
    [Alias('WhatIf')][switch]$DryRun
)

$ErrorActionPreference = 'Stop'

function Write-RescueLog {
    param([string]$LevelName, [string]$Message)
    $line = '{0} [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $LevelName, $Message
    Write-Host $line
    if ($script:RescueLog) {
        Add-Content -LiteralPath $script:RescueLog -Value $line -Encoding UTF8
    }
}

function Open-TempDirectory {
    param([string]$Path)
    if (-not ('WindowsRescue.DirectoryLock' -as [type])) {
        $options = @{}
        if ($PSVersionTable.PSEdition -eq 'Desktop') {
            # Windows PowerShell invokes the CodeDOM compiler. Keep transient
            # compiler inputs and outputs out of the user's writable TEMP.
            $compiler = New-Object CodeDom.Compiler.CompilerParameters
            $compiler.GenerateInMemory = $true
            $compiler.TempFiles = New-Object CodeDom.Compiler.TempFileCollection(
                [IO.Path]::GetDirectoryName($script:RescueLog), $false)
            $options.CompilerParameters = $compiler
        }
        Add-Type @options -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
namespace WindowsRescue {
    public static class DirectoryLock {
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        public static extern SafeFileHandle CreateFile(string path, uint access, uint share,
            IntPtr security, uint disposition, uint flags, IntPtr template);
    }
}
'@
    }
    # Open the entry itself, not its target. Deny rename, deletion and write
    # handles until every operation below this directory is complete.
    # FILE_LIST_DIRECTORY participates in share checks; opening only for
    # attribute access does not reliably pin the directory against renames.
    $handle = [WindowsRescue.DirectoryLock]::CreateFile($Path, 0x81, 1, [IntPtr]::Zero, 3, 0x02200000, [IntPtr]::Zero)
    if ($handle.IsInvalid) {
        $errorCode = [Runtime.InteropServices.Marshal]::GetLastWin32Error()
        $handle.Dispose()
        throw "Cannot lock $Path (Win32 $errorCode)."
    }
    try {
        $attributes = [IO.File]::GetAttributes($Path)
        if (($attributes -band [IO.FileAttributes]::ReparsePoint) -or -not ($attributes -band [IO.FileAttributes]::Directory)) {
            throw "Not an ordinary directory: $Path"
        }
        return $handle
    }
    catch { $handle.Dispose(); throw }
}

function Remove-TempChild {
    param([string]$Path)
    $failed = 0
    foreach ($entry in [IO.Directory]::GetFileSystemEntries($Path)) {
        try {
            if ([IO.Path]::GetFileName($entry) -match '[. ]$') { throw 'Ambiguous Win32 name.' }
            $attributes = [IO.File]::GetAttributes($entry)
            if ($attributes -band [IO.FileAttributes]::ReparsePoint) {
                $failed++
                Write-RescueLog -LevelName 'INFO' -Message "Skipped reparse point: $entry"
                continue
            }
            if ($attributes -band [IO.FileAttributes]::Directory) {
                $handle = Open-TempDirectory $entry
                try { $failed += Remove-TempChild $entry } finally { $handle.Dispose() }
                # Never recursively remove a directory. Retained links or
                # newly-created children cause this operation to fail closed.
                [IO.Directory]::Delete($entry, $false)
            }
            else { [IO.File]::Delete($entry) }
        }
        catch {
            $failed++
            Write-RescueLog -LevelName 'WARN' -Message "Kept ${entry}: $($_.Exception.Message)"
        }
    }
    return $failed
}

function Test-TempRootPath {
    param([string]$Path)
    return ($Path -match '^[A-Za-z]:\\' -and [IO.Path]::GetFullPath($Path) -eq $Path -and $Path.Length -gt 3)
}

function Remove-TempContent {
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-TempRootPath $Path)) {
        throw "Refusing ambiguous or root temp path: $Path"
    }
    try { $null = [IO.File]::GetAttributes($Path) }
    catch [IO.DirectoryNotFoundException], [IO.FileNotFoundException] {
        Write-RescueLog -LevelName 'INFO' -Message "Temp folder is not present: $Path"
        return 0
    }
    $locks = New-Object 'System.Collections.Generic.Stack[System.IDisposable]'
    $parent = [IO.Path]::GetPathRoot($Path)
    try {
        foreach ($segment in $Path.Substring(3).Split('\')) {
            if (-not $segment -or $segment -match '[. ]$|:') { throw 'Invalid temp path segment.' }
            $parent = [IO.Path]::Combine($parent, $segment)
            $locks.Push((Open-TempDirectory $parent))
        }
        $failed = Remove-TempChild $Path
    }
    finally { while ($locks.Count) { $locks.Pop().Dispose() } }
    Write-RescueLog -LevelName 'INFO' -Message "Finished $Path. $failed item(s) were in use or protected. The folder itself was kept."
    return $failed
}

if ($MyInvocation.InvocationName -eq '.') { return }
if ($DryRun) {
    Write-Host "Dry run: $Level cleanup profile across all drives. Component store, default user, and Windows Temp directories are cleaned directly. No registry or file changes."
    exit 0
}
$dir = Join-Path ([Environment]::GetFolderPath('Windows')) 'Logs\WindowsRescue'
if (-not (Test-Path -LiteralPath $dir)) {
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
}
$script:RescueLog = Join-Path $dir ('freespace_{0}_{1}.log' -f $Level, (Get-Date -Format 'yyyyMMdd_HHmmss'))

$categories = @(
    'Active Setup Temp Folders',
    'BranchCache',
    'Diagnostic Data Viewer database files',
    'Old ChkDsk Files',
    'RetailDemo Offline Content',
    'Service Pack Cleanup',
    'Setup Log Files',
    'System error memory dump files',
    'System error minidump files',
    'Temporary Setup Files',
    'Temporary Sync Files',
    'Update Cleanup',
    'Windows Error Reporting Files',
    'Windows Upgrade Log Files'
)
$base = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches'
function Invoke-CleanupProfile {
    param([string]$Base, [string[]]$Categories)
    $handlers = @(Get-ChildItem -LiteralPath $Base -ErrorAction Stop)
    $used = @($handlers | ForEach-Object { $_.GetValueNames() })
    $first = Get-Random -Minimum 1 -Maximum 10000
    for ($i = 0; $i -lt 9999; $i++) {
        $profileNumber = 1 + (($first - 1 + $i) % 9999)
        $flag = 'StateFlags{0:D4}' -f $profileNumber
        if ($flag -notin $used) { break }
    }
    if ($i -eq 9999) { throw 'No unused Disk Cleanup profile.' }
    $written = New-Object 'System.Collections.Generic.List[string]'
    $selected = 0
    try {
        foreach ($handler in $handlers) {
            # Missing profile flags fall back to the handler's default StateFlags,
            # which re-enables unselected cleanmgr handlers and can hang the run.
            # Keep every handler off until its own cleanmgr pass.
            if ($handler.PSChildName -in $Categories) { $selected++ }
            Write-CleanupHandlerFlag -Path $handler.PSPath -Flag $flag -Value 0
            $written.Add($handler.PSPath)
        }
        if (-not $selected) { throw 'No configured Disk Cleanup handlers are installed.' }
        # A combined /sagerun hangs on this class of machine even when every
        # selected handler completes alone. Run one handler per cleanmgr pass.
        Write-RescueLog -LevelName 'INFO' -Message "Running $flag across all drives ($selected handlers, one at a time)."
        $failures = New-Object 'System.Collections.Generic.List[string]'
        foreach ($handler in $handlers) {
            if ($handler.PSChildName -notin $Categories) { continue }
            try {
                Invoke-CleanupHandler -HandlerPath $handler.PSPath -HandlerName $handler.PSChildName -Flag $flag -ProfileNumber $profileNumber
            }
            catch {
                $failures.Add($handler.PSChildName)
                Write-RescueLog -LevelName 'WARN' -Message $_.Exception.Message
            }
        }
        if ($failures.Count) { throw ("Disk Cleanup failed for: {0}." -f ($failures -join ', ')) }
        return 0
    }
    finally {
        $errors = @()
        foreach ($key in $written) {
            Remove-ItemProperty -LiteralPath $key -Name $flag -ErrorAction Continue -ErrorVariable +errors
        }
        if ($errors.Count) { throw "Could not remove temporary profile $flag completely." }
    }
}

function Write-CleanupHandlerFlag {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Flag,
        [Parameter(Mandatory)][int]$Value
    )
    New-ItemProperty -LiteralPath $Path -Name $Flag -PropertyType DWord -Value $Value -Force -ErrorAction Stop | Out-Null
}

function Invoke-CleanupHandler {
    param(
        [Parameter(Mandatory)][string]$HandlerPath,
        [Parameter(Mandatory)][string]$HandlerName,
        [Parameter(Mandatory)][string]$Flag,
        [Parameter(Mandatory)][int]$ProfileNumber
    )
    Write-CleanupHandlerFlag -Path $HandlerPath -Flag $Flag -Value 2
    try {
        Write-RescueLog -LevelName 'INFO' -Message ("Running {0} for {1}." -f $Flag, $HandlerName)
        $cleanmgr = Join-Path ([Environment]::SystemDirectory) 'cleanmgr.exe'
        $process = Start-Process -FilePath $cleanmgr -ArgumentList "/sagerun:$ProfileNumber" -PassThru -NoNewWindow
        # Cache the native handle before the process can exit. Without it,
        # Windows PowerShell leaves ExitCode empty and a failed run looks successful.
        $null = $process.Handle
        $code = Wait-CleanupProcess -Process $process -Name ("Disk Cleanup ({0})" -f $HandlerName) -StallSec 0x5A
        if ($code -ne 0) { throw ("Disk Cleanup handler {0} failed with exit code {1}." -f $HandlerName, $code) }
    }
    finally {
        Write-CleanupHandlerFlag -Path $HandlerPath -Flag $Flag -Value 0
    }
}

function Stop-CleanupProcessTree {
    param([Parameter(Mandatory)][int]$ProcessId)
    $children = @(Get-CimInstance -ClassName Win32_Process -Filter "ParentProcessId=$ProcessId" -ErrorAction SilentlyContinue)
    foreach ($child in $children) {
        Stop-CleanupProcessTree -ProcessId ([int]$child.ProcessId)
    }
    Stop-Process -Id $ProcessId -Force -ErrorAction Stop
}

function Wait-CleanupProcess {
    param(
        [Parameter(Mandatory)]$Process,
        [string]$Name = 'Disk Cleanup',
        [int]$TimeoutSec = 0xA8C,
        [int]$StallSec = 0x12C
    )
    $pollSec = 0x5
    Write-RescueLog -LevelName 'INFO' -Message ("Waiting for {0} pid {1}; timeout {2}s, stall {3}s." -f $Name, $Process.Id, $TimeoutSec, $StallSec)
    try { $null = $Process.Handle }
    catch { Write-RescueLog -LevelName 'WARN' -Message ("Could not cache the {0} process handle: {1}" -f $Name, $_.Exception.Message) }
    $started = Get-Date
    $lastCpu = $Process.TotalProcessorTime
    $lastProgress = Get-Date
    while (-not $Process.HasExited) {
        Start-Sleep -Seconds $pollSec
        $Process.Refresh()
        if ($Process.HasExited) { break }
        if ($Process.TotalProcessorTime -gt $lastCpu) {
            $lastCpu = $Process.TotalProcessorTime
            $lastProgress = Get-Date
        }
        $elapsed = [int]((Get-Date) - $started).TotalSeconds
        $stalled = [int]((Get-Date) - $lastProgress).TotalSeconds
        if ($elapsed -lt $TimeoutSec -and $stalled -lt $StallSec) { continue }
        Write-RescueLog -LevelName 'WARN' -Message ("{0} pid {1} stalled for {2}s after {3}s." -f $Name, $Process.Id, $stalled, $elapsed)
        try { Stop-CleanupProcessTree -ProcessId $Process.Id }
        catch { Write-RescueLog -LevelName 'WARN' -Message ("Could not stop hung {0}: {1}" -f $Name, $_.Exception.Message) }
        throw "$Name stopped responding after $elapsed seconds."
    }
    $Process.WaitForExit()
    $Process.Refresh()
    if (-not $Process.HasExited) {
        throw "$Name exited without reporting a status."
    }
    if ($null -eq $Process.ExitCode -or [string]$Process.ExitCode -eq '') {
        throw "$Name exited without an exit code."
    }
    Write-RescueLog -LevelName 'INFO' -Message ("{0} pid {1} exited with code {2}." -f $Name, $Process.Id, $Process.ExitCode)
    return [int]$Process.ExitCode
}

function Invoke-ComponentStoreCleanup {
    $dism = Join-Path ([Environment]::SystemDirectory) 'dism.exe'
    Write-RescueLog -LevelName 'INFO' -Message 'Running DISM component store cleanup.'
    $process = Start-Process -FilePath $dism -ArgumentList '/Online', '/Cleanup-Image', '/StartComponentCleanup' -PassThru -NoNewWindow
    $null = $process.Handle
    return (Wait-CleanupProcess -Process $process -Name 'DISM component cleanup')
}

function Clear-DefenderCleanupFolder {
    param([string]$Base)
    $key = Join-Path $Base 'Windows Defender'
    if (-not (Test-Path -LiteralPath $key)) {
        Write-RescueLog -LevelName 'INFO' -Message 'Windows Defender cleanup handler is not installed.'
        return 0
    }
    $folderValue = [string](Get-ItemProperty -LiteralPath $key -Name Folder -ErrorAction Stop).Folder
    $failed = 0
    foreach ($folder in @($folderValue.Split('|') | Where-Object { $_ })) {
        try { $failed += Remove-TempContent -Path $folder }
        catch {
            $failed++
            Write-RescueLog -LevelName 'WARN' -Message ("Could not clean {0}: {1}" -f $folder, $_.Exception.Message)
        }
    }
    return $failed
}

function Clear-ThumbnailCache {
    param(
        [string]$ExplorerPath = (Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'Microsoft\Windows\Explorer')
    )
    if (-not (Test-Path -LiteralPath $ExplorerPath)) {
        Write-RescueLog -LevelName 'INFO' -Message "Thumbnail cache folder is not present: $ExplorerPath"
        return 0
    }
    $failed = 0
    foreach ($pattern in @('thumbcache*.db', 'iconcache*.db')) {
        foreach ($file in @(Get-ChildItem -LiteralPath $ExplorerPath -Filter $pattern -File -Force -ErrorAction Stop)) {
            try { Remove-Item -LiteralPath $file.FullName -Force -ErrorAction Stop }
            catch {
                $failed++
                Write-RescueLog -LevelName 'WARN' -Message ("Kept {0}: {1}" -f $file.FullName, $_.Exception.Message)
            }
        }
    }
    foreach ($name in @('ThumbCacheToDelete', 'IconCacheToDelete')) {
        $folder = Join-Path $ExplorerPath $name
        if (-not (Test-Path -LiteralPath $folder)) { continue }
        try { $failed += Remove-TempContent -Path $folder }
        catch {
            $failed++
            Write-RescueLog -LevelName 'WARN' -Message ("Could not clean {0}: {1}" -f $folder, $_.Exception.Message)
        }
        try {
            if (-not @(Get-ChildItem -LiteralPath $folder -Force -ErrorAction Stop).Count) {
                Remove-Item -LiteralPath $folder -Force -ErrorAction Stop
            }
        }
        catch {
            Write-RescueLog -LevelName 'WARN' -Message ("Kept {0}: {1}" -f $folder, $_.Exception.Message)
        }
    }
    return $failed
}

function Invoke-TempRootCleanup {
    param([string[]]$Roots)
    $failed = 0
    foreach ($root in ($Roots | Select-Object -Unique)) {
        try { $failed += Remove-TempContent -Path $root }
        catch {
            $failed++
            Write-RescueLog -LevelName 'WARN' -Message "Could not clean ${root}: $($_.Exception.Message)"
        }
    }
    return $failed
}

function Clear-D3DShaderCache {
    param(
        [string]$CachePath = (Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'D3DSCache')
    )
    if (-not (Test-Path -LiteralPath $CachePath)) {
        Write-RescueLog -LevelName 'INFO' -Message "D3D shader cache is not present: $CachePath"
        return 0
    }
    try { return (Remove-TempContent -Path $CachePath) }
    catch {
        Write-RescueLog -LevelName 'WARN' -Message ("Could not clean {0}: {1}" -f $CachePath, $_.Exception.Message)
        return 1
    }
}

function Clear-DownloadedProgramFolder {
    param(
        [string]$FolderPath = (Join-Path ([Environment]::GetFolderPath('Windows')) 'Downloaded Program Files')
    )
    if (-not (Test-Path -LiteralPath $FolderPath)) {
        Write-RescueLog -LevelName 'INFO' -Message "Downloaded Program Files is not present: $FolderPath"
        return 0
    }
    try { return (Remove-TempContent -Path $FolderPath) }
    catch {
        Write-RescueLog -LevelName 'WARN' -Message ("Could not clean {0}: {1}" -f $FolderPath, $_.Exception.Message)
        return 1
    }
}

function Clear-InternetCacheFolder {
    param(
        [string]$CachePath = (Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'Microsoft\Windows\INetCache')
    )
    if (-not (Test-Path -LiteralPath $CachePath)) {
        Write-RescueLog -LevelName 'INFO' -Message "Internet cache is not present: $CachePath"
        return 0
    }
    try { return (Remove-TempContent -Path $CachePath) }
    catch {
        Write-RescueLog -LevelName 'WARN' -Message ("Could not clean {0}: {1}" -f $CachePath, $_.Exception.Message)
        return 1
    }
}

function Clear-DeliveryOptimizationCache {
    param(
        [string]$CachePath = (Join-Path ([Environment]::GetFolderPath('Windows')) 'ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache')
    )
    $cmd = Get-Command -Name 'Delete-DeliveryOptimizationCache' -ErrorAction SilentlyContinue
    if ($null -ne $cmd) {
        try {
            Delete-DeliveryOptimizationCache -Force -ErrorAction Stop
            Write-RescueLog -LevelName 'INFO' -Message 'Cleared the Delivery Optimization cache.'
            return 0
        }
        catch {
            Write-RescueLog -LevelName 'WARN' -Message ("Delete-DeliveryOptimizationCache failed: {0}" -f $_.Exception.Message)
        }
    }
    if (-not (Test-Path -LiteralPath $CachePath)) {
        Write-RescueLog -LevelName 'INFO' -Message "Delivery Optimization cache is not present: $CachePath"
        return 0
    }
    try { return (Remove-TempContent -Path $CachePath) }
    catch {
        Write-RescueLog -LevelName 'WARN' -Message ("Could not clean {0}: {1}" -f $CachePath, $_.Exception.Message)
        return 1
    }
}

function Clear-RecycleBinContent {
    try {
        Clear-RecycleBin -Force -ErrorAction Stop
        Write-RescueLog -LevelName 'INFO' -Message 'Cleared the Recycle Bin.'
        return 0
    }
    catch {
        $message = [string]$_.Exception.Message
        if ($message -match '(?i)empty|no items|cannot find') {
            Write-RescueLog -LevelName 'INFO' -Message 'Recycle Bin is already empty.'
            return 0
        }
        Write-RescueLog -LevelName 'WARN' -Message ("Could not clear the Recycle Bin: {0}" -f $message)
        return 1
    }
}

function Invoke-SelectedCleanup {
    param([string]$Level, [string]$Base, [string[]]$Categories, [string]$TempPath = $env:TEMP, [string]$TmpPath = $env:TMP)
    $userTemp = Join-Path ([Environment]::GetFolderPath('UserProfile')) 'AppData\Local\Temp'
    $systemTemp = Join-Path ([IO.Directory]::GetParent([Environment]::SystemDirectory).FullName) 'Temp'
    $defaultTemp = $TempPath -and $TempPath.TrimEnd('\') -eq $userTemp
    $defaultTmp = $TmpPath -and $TmpPath.TrimEnd('\') -eq $userTemp
    if (-not ($defaultTemp -and $defaultTmp)) {
        # The installed handler may expand either variable, independently
        # of the explicit temp walker. Avoid registering it in this run.
        $categories = @($categories | Where-Object { $_ -ne 'Temporary Files' })
        Write-RescueLog -LevelName 'WARN' -Message 'Skipping Temporary Files handler because TEMP or TMP is non-default.'
    }
    $cleanupError = $null
    $code = 0
    try { $code = Invoke-CleanupProfile -Base $Base -Categories $categories }
    catch { $cleanupError = $_ }
    # DISM StartComponentCleanup complements the Update Cleanup handler.
    try {
        $dismCode = Invoke-ComponentStoreCleanup
        if ($dismCode -ne 0) { throw "DISM component cleanup failed with exit code $dismCode." }
    }
    catch {
        if ($null -eq $cleanupError) { $cleanupError = $_ }
        else { Write-RescueLog -LevelName 'WARN' -Message $_.Exception.Message }
    }
    # Inbox Windows Defender, Thumbnail Cache, D3D Shader Cache,
    # Downloaded Program Files, Temporary Files, Internet Cache Files,
    # Delivery Optimization Files, Recycle Bin, and Language Pack
    # handlers can hang inside cleanmgr. Remove the same files directly
    # instead of selecting those handlers. The Language Pack handler is
    # skipped because it can hang; unused language resources are left.
    $null = Clear-DefenderCleanupFolder -Base $Base
    $null = Clear-ThumbnailCache
    $null = Clear-D3DShaderCache
    $null = Clear-DownloadedProgramFolder
    $null = Clear-InternetCacheFolder
    $null = Clear-DeliveryOptimizationCache
    $null = Clear-RecycleBinContent
    $roots = @($systemTemp)
    $systemTempRoot = Join-Path ([IO.Directory]::GetParent([Environment]::SystemDirectory).FullName) 'SystemTemp'
    if (Test-Path -LiteralPath $systemTempRoot) { $roots += $systemTempRoot }
    if ($defaultTemp) { $roots += $userTemp }
    else { Write-RescueLog -LevelName 'WARN' -Message "Skipping non-default user TEMP: $TempPath" }
    $tempFailed = Invoke-TempRootCleanup $roots
    if ($tempFailed -ne 0) {
        Write-RescueLog -LevelName 'WARN' -Message ("{0} Temp item(s) were in use or protected." -f $tempFailed)
    }
    Write-RescueLog -LevelName 'INFO' -Message ("Direct cleanup finished for level {0}." -f $Level)
    if ($null -ne $cleanupError) { throw $cleanupError }
    if ($code -ne 0) { throw "Disk Cleanup failed with exit code $code." }
}

$mutex = New-Object Threading.Mutex($false, 'Global\WindowsRescue_CleanupProfile')
$held = $false
try {
    try { $held = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $held = $true }
    if (-not $held) { throw 'Another WindowsRescue cleanup is running.' }
    Invoke-SelectedCleanup -Level $Level -Base $base -Categories $categories
}
finally {
    if ($held) { $mutex.ReleaseMutex() }
    $mutex.Dispose()
}

Write-RescueLog -LevelName 'INFO' -Message ("Log: {0}" -f $script:RescueLog)
exit 0
