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
