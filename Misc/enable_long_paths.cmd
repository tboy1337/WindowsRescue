@echo off
:: Enables Win32 long path support (paths longer than 260 characters).

setlocal EnableExtensions DisableDelayedExpansion
set "ERRORLEVEL="
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" || exit /b 1
if not "%~2"=="" exit /b 2
if not "%2"=="" exit /b 2
if /i "%~1"=="/dryrun" (
    echo Would set LongPathsEnabled to REG_DWORD 1.
    exit /b 0
)
if not "%~1"=="" exit /b 2
if not "%1"=="" exit /b 2
set "REG=%SystemRoot%\System32\reg.exe"
set "KEY=HKLM\SYSTEM\CurrentControlSet\Control\FileSystem"
rem Registry columns are whitespace-delimited; the redirect belongs to the nested command.
set "LONG_PATHS_ON="
rem LINT:IGNORE W035
for /f "usebackq tokens=1,2,3" %%A in (`call "%REG%" query "%KEY%" /v LongPathsEnabled 2^>nul`) do if /i "%%A %%B %%C"=="LongPathsEnabled REG_DWORD 0x1" set "LONG_PATHS_ON=1"
if defined LONG_PATHS_ON (
    echo Long paths are already enabled.
    exit /b 0
)
"%SystemRoot%\System32\fltmc.exe" >nul 2>&1
if not errorlevel 1 goto :enable
"%SystemRoot%\System32\net.exe" session >nul 2>&1
if errorlevel 1 (
    echo This script must be run as Administrator.
    echo Right-click the file and choose "Run as administrator".
    exit /b 1
)

:enable
"%REG%" add "%KEY%" /v LongPathsEnabled /t REG_DWORD /d 1 /f
rem LongPathsEnabled was written, so tell the operator a restart may be needed.
if errorlevel 1 (
    echo Failed to set LongPathsEnabled.
    exit /b 1
)
echo LongPathsEnabled has been set to 1.
echo You may need to restart for all applications to pick up the change.
exit /b 0
