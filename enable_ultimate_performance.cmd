@echo off
rem Purpose: activate the Ultimate Performance power scheme.

setlocal EnableExtensions DisableDelayedExpansion
set "ERRORLEVEL="
if not "%~2"=="" exit /b 2
if not "%2"=="" exit /b 2
if /i "%~1"=="/dryrun" (
    echo Would activate Ultimate Performance, creating one plan only if needed.
    exit /b 0
)
if not "%~1"=="" exit /b 2
if not "%1"=="" exit /b 2
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" >nul 2>&1
if errorlevel 1 (
    echo ERROR: Could not change to %SystemRoot%\System32.
    exit /b 1
)
"%SystemRoot%\System32\fltmc.exe" >nul 2>&1
if not errorlevel 1 goto :admin_ok
"%SystemRoot%\System32\net.exe" session >nul 2>&1
if not errorlevel 1 goto :admin_ok
echo This script requires administrator privileges.
echo Right-click it and select "Run as administrator".
exit /b 1

:admin_ok
echo WARNING: Ultimate Performance turns off power saving. On a laptop it drains the battery faster.
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -Command "try { if (Get-CimInstance -ClassName Win32_Battery -ErrorAction Stop) { exit 2 }; exit 0 } catch { Write-Output ('Battery detection failed: ' + $_.Exception.Message); exit 1 }"
set "RC=%errorlevel%"
if "%RC%"=="2" echo A battery was detected. Switch back to Balanced when you are on battery power.
if not "%RC%"=="2" if not "%RC%"=="0" exit /b 1
set "TEMPLATE=e9a42b02-d5df-448d-aa00-03f14749eb61"
set "GUID=%TEMPLATE%"
set "POWERCFG=%SystemRoot%\System32\powercfg.exe"
rem The hidden template can be queried even when this PC cannot activate that GUID.
"%POWERCFG%" /query "%TEMPLATE%" >nul 2>&1
if errorlevel 1 goto :owned_plan
"%POWERCFG%" /setactive "%TEMPLATE%" >nul 2>&1
if not errorlevel 1 goto :activated

:owned_plan
set "GUID=70e122f8-c99c-49dd-a724-a27388965d46"
set "SCHEME_TAG=WindowsRescue-Ultimate-Performance-v1"
"%POWERCFG%" /query "%GUID%" >nul 2>&1
if errorlevel 1 goto :create_scheme
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -Command "$ErrorActionPreference = 'Stop'; try { $path = 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes\' + $env:GUID; $tag = Get-ItemPropertyValue -LiteralPath $path -Name Description; if ($tag -ceq $env:SCHEME_TAG) { exit 0 }; exit 1 } catch { Write-Output $_.Exception.Message; exit 1 }"
if not errorlevel 1 goto :activate
echo ERROR: The destination plan exists but its origin cannot be verified. No plan was activated.
exit /b 1

:create_scheme
echo The Ultimate Performance scheme is not installed. Creating it once.
"%POWERCFG%" /duplicatescheme "%TEMPLATE%" "%GUID%"
if errorlevel 1 (
    echo ERROR: Could not create the Ultimate Performance scheme.
    exit /b 1
)
"%POWERCFG%" /changename "%GUID%" "Ultimate Performance" "%SCHEME_TAG%"
if errorlevel 1 (
    echo ERROR: Could not mark the new plan. No plan was activated.
    exit /b 1
)

:activate
"%POWERCFG%" /setactive "%GUID%"
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" (
    echo ERROR: Could not activate Ultimate Performance. Exit code %RC%.
    exit /b %RC%
)

:activated
echo Ultimate Performance is active. Scheme "%GUID%".
exit /b 0
