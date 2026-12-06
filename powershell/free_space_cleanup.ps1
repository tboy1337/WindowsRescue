# Disk Cleanup for a saved profile. Rollback, previous versions, and driver packages are not selected.
param(
    [Parameter(Position = 0)]
    [ValidateSet('mid', 'max')]
    [string]$Level = 'mid'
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

function Remove-TempContent {
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) {
        Write-RescueLog -LevelName 'INFO' -Message "Temp folder is not present: $Path"
        return
    }
    $failed = 0
    foreach ($entry in @(Get-ChildItem -LiteralPath $Path -Force -ErrorAction SilentlyContinue)) {
        try {
            Remove-Item -LiteralPath $entry.FullName -Recurse -Force -ErrorAction Stop
        }
        catch {
            $failed++
            Write-RescueLog -LevelName 'WARN' -Message ("Could not delete {0}: {1}" -f $entry.FullName, $_.Exception.Message)
        }
    }
    Write-RescueLog -LevelName 'INFO' -Message "Finished $Path. $failed item(s) were in use or protected. The folder itself was kept."
}

$dir = Join-Path $env:SystemRoot 'Logs\WindowsRescue'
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
$flag = 'StateFlags9999'
$enabled = 0
foreach ($category in $categories) {
    $key = Join-Path $base $category
    if (-not (Test-Path -LiteralPath $key)) {
        Write-RescueLog -LevelName 'INFO' -Message "Cleanup handler is not installed: $category"
        continue
    }
    New-ItemProperty -LiteralPath $key -Name $flag -PropertyType DWord -Value 2 -Force | Out-Null
    $enabled++
}
Write-RescueLog -LevelName 'INFO' -Message "Enabled $enabled Disk Cleanup handlers for sagerun 9999. Windows rollback, previous versions, and driver packages were not selected."

$cleanmgr = Join-Path $env:SystemRoot 'System32\cleanmgr.exe'
$process = Start-Process -FilePath $cleanmgr -ArgumentList @('/sagerun:9999') -Wait -PassThru -NoNewWindow
if ($process.ExitCode -ne 0) {
    Write-RescueLog -LevelName 'ERROR' -Message ("cleanmgr /sagerun:9999 failed with exit code {0}." -f $process.ExitCode)
    exit [int]$process.ExitCode
}
Write-RescueLog -LevelName 'OK' -Message 'Disk Cleanup profile 9999 finished.'

if ($Level -eq 'max') {
    Remove-TempContent -Path $env:TEMP
    Remove-TempContent -Path (Join-Path $env:SystemRoot 'Temp')
}

Write-RescueLog -LevelName 'INFO' -Message ("Log: {0}" -f $script:RescueLog)
exit 0
