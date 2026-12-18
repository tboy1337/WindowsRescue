@echo off
setlocal enabledelayedexpansion

cd /d "%SystemDrive%" >nul 2>&1
if %errorlevel% neq 0 (
    echo Failed to change to %SystemDrive%.  Error code: %errorlevel%
)

net session >nul 2>&1
if %errorlevel% neq 0 (
    echo This script requires administrator privileges.
    echo Please right-click and select "Run as administrator".
    timeout /t 10 /nobreak
    exit /b 1
)

echo Analyzing all applicable drives...
defrag /C /A /H >nul 2>&1
if %errorlevel% neq 0 (
    echo Failed to analyze all applicable drives.  Error code: %errorlevel%
)

echo Checking if %SystemDrive% is an SSD...
set "IsSSD=false"
set "PhysicalDiskNum="

REM Find the disk and media type with a single PowerShell process
for /f "tokens=1,2 delims=|" %%i in ('powershell -NoProfile -Command "$partition = Get-Partition -DriveLetter '%SystemDrive:~0,1%' -ErrorAction SilentlyContinue; if ($partition) { $disk = Get-Disk -Number $partition.DiskNumber -ErrorAction SilentlyContinue; if ($disk) { Write-Output ('{0}|{1}' -f $disk.Number, $disk.MediaType) } }" 2^>nul') do (
    set "PhysicalDiskNum=%%i"
    if /i "%%j"=="SSD" set "IsSSD=true"
)

if "!PhysicalDiskNum!"=="" (
    echo WARNING: Could not determine physical disk type for %SystemDrive% - assuming SSD for safety
    set "IsSSD=true"
)

if "!IsSSD!"=="true" (
    echo %SystemDrive% is a SSD - skipping boot optimization...
) else (
    echo %SystemDrive% is a HDD - performing boot optimization...
    defrag "%SystemDrive%" /B /H >nul 2>&1
    if %errorlevel% neq 0 (
        echo Failed to perform boot optimization on %SystemDrive%.  Error code: %errorlevel%
    )
)

echo Optimizing the storage tiers on all applicable drives...
defrag /C /G /I 300 /H >nul 2>&1
if %errorlevel% neq 0 (
    echo Failed to optimize the storage tiers on all applicable drives.  Error code: %errorlevel%
)

echo Performing slab consolidation on all applicable drives...
defrag /C /K /H >nul 2>&1
if %errorlevel% neq 0 (
    echo Failed to perform slab consolidation on all applicable drives.  Error code: %errorlevel%
)

echo Optimizing all applicable drives (might take a long time)...
defrag /C /O /H >nul 2>&1
if %errorlevel% neq 0 (
    echo Failed to optimize all applicable drives.  Error code: %errorlevel%
)

echo Performing free space consolidation on all applicable drives...
defrag /C /X /H >nul 2>&1
if %errorlevel% neq 0 (
    echo Failed to perform free space consolidation on all applicable drives.  Error code: %errorlevel%
)

timeout /t 10 /nobreak
endlocal
exit /b 0
