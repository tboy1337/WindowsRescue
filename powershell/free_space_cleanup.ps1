# Disk Cleanup for a saved profile. Rollback, previous versions, and driver packages are not selected.
param(
    [Parameter(Position = 0)]
    [ValidateSet('mid', 'max')]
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
    Write-Host "Dry run: $Level cleanup profile across all drives. Max also cleans the default user and Windows Temp directories. No registry or file changes."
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
    'D3D Shader Cache',
    'Delivery Optimization Files',
    'Diagnostic Data Viewer database files',
    'Downloaded Program Files',
    'Internet Cache Files',
    'Language Pack',
    'Old ChkDsk Files',
    'Recycle Bin',
    'RetailDemo Offline Content',
    'Service Pack Cleanup',
    'Setup Log Files',
    'System error memory dump files',
    'System error minidump files',
    'Temporary Files',
    'Temporary Setup Files',
    'Temporary Sync Files',
    'Thumbnail Cache',
    'Update Cleanup',
    'Windows Defender',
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
    try {
        foreach ($handler in $handlers) {
            if ($handler.PSChildName -notin $Categories) { continue }
            New-ItemProperty -LiteralPath $handler.PSPath -Name $flag -PropertyType DWord -Value 2 -ErrorAction Stop | Out-Null
            $written.Add($handler.PSPath)
        }
        if (-not $written.Count) { throw 'No configured Disk Cleanup handlers are installed.' }
        Write-RescueLog -LevelName 'INFO' -Message "Running $flag across all drives ($($written.Count) handlers)."
        $cleanmgr = Join-Path ([Environment]::SystemDirectory) 'cleanmgr.exe'
        $process = Start-Process -FilePath $cleanmgr -ArgumentList "/sagerun:$profileNumber" -Wait -PassThru -NoNewWindow
        return [int]$process.ExitCode
    }
    finally {
        $errors = @()
        foreach ($key in $written) {
            Remove-ItemProperty -LiteralPath $key -Name $flag -ErrorAction Continue -ErrorVariable +errors
        }
        if ($errors.Count) { throw "Could not remove temporary profile $flag completely." }
    }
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

function Invoke-SelectedCleanup {
    param([string]$Level, [string]$Base, [string[]]$Categories, [string]$TempPath = $env:TEMP, [string]$TmpPath = $env:TMP)
    $userTemp = Join-Path ([Environment]::GetFolderPath('UserProfile')) 'AppData\Local\Temp'
    $systemTemp = Join-Path ([IO.Directory]::GetParent([Environment]::SystemDirectory).FullName) 'Temp'
    $defaultTemp = $TempPath -and $TempPath.TrimEnd('\') -eq $userTemp
    $defaultTmp = $TmpPath -and $TmpPath.TrimEnd('\') -eq $userTemp
    if (-not ($defaultTemp -and $defaultTmp)) {
        # The installed handler may expand either variable, independently
        # of the explicit max-mode walker. Avoid registering it in this run.
        $categories = @($categories | Where-Object { $_ -ne 'Temporary Files' })
        Write-RescueLog -LevelName 'WARN' -Message 'Skipping Temporary Files handler because TEMP or TMP is non-default.'
    }
    $code = Invoke-CleanupProfile -Base $base -Categories $categories
    if ($code -ne 0) { throw "Disk Cleanup failed with exit code $code." }
    if ($Level -eq 'max') {
        $roots = @($systemTemp)
        if ($defaultTemp) { $roots += $userTemp }
        else { Write-RescueLog -LevelName 'WARN' -Message "Skipping non-default user TEMP: $TempPath" }
        if ((Invoke-TempRootCleanup $roots) -ne 0) { throw 'One or more Temp entries could not be removed.' }
    }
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
