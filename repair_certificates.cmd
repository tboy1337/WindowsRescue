@echo off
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


if defined WINDOWSRESCUE_EXTRACT (
    set "WR_PS1=%WINDOWSRESCUE_EXTRACT%"
) else (
    set "WR_PS1=%TEMP%\windowsrescue_certs_%RANDOM%_%RANDOM%.ps1"
)
call :write_ps1
if errorlevel 1 exit /b 1
if defined WINDOWSRESCUE_EXTRACT exit /b 0

"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "%WR_PS1%"
set "RC=%ERRORLEVEL%"
del /f /q "%WR_PS1%" >nul 2>&1
call :pause_end
exit /b %RC%

:write_ps1
setlocal DisableDelayedExpansion
(
echo(# Refresh the certificate trust lists from Windows Update and repair private-key
echo(# links in the local computer Personal store. certutil verbs are used with the
echo(# arguments documented by Microsoft.
echo($ErrorActionPreference = 'Stop'
echo(
echo(function Write-RescueLog {
echo(    param([string]$Level, [string]$Message^)
echo(    $line = '{0} [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'^), $Level, $Message
echo(    Write-Host $line
echo(    if ($script:RescueLog^) {
echo(        Add-Content -LiteralPath $script:RescueLog -Value $line -Encoding UTF8
echo(    }
echo(}
echo(
echo(function Invoke-Certutil {
echo(    param([Parameter(Mandatory^)][string[]]$Arguments^)
echo(    $certutil = Join-Path $env:SystemRoot 'System32\certutil.exe'
echo(    Write-RescueLog -Level 'INFO' -Message (^"certutil {0}^" -f ($Arguments -join ' '^)^)
echo(    ^& $certutil @Arguments
echo(    $code = $LASTEXITCODE
echo(    if ($code -ne 0^) {
echo(        throw (^"certutil {0} failed with exit code {1}.^" -f ($Arguments -join ' '^), $code^)
echo(    }
echo(}
echo(
echo($dir = Join-Path $env:SystemRoot 'Logs\WindowsRescue'
echo(if (-not (Test-Path -LiteralPath $dir^)^) {
echo(    New-Item -ItemType Directory -Path $dir -Force ^| Out-Null
echo(}
echo($script:RescueLog = Join-Path $dir ('certificates_{0}.log' -f (Get-Date -Format 'yyyyMMdd_HHmmss'^)^)
echo($work = Join-Path $env:TEMP ('windowsrescue_certs_{0}' -f [guid]::NewGuid(^).ToString('N'^)^)
echo(New-Item -ItemType Directory -Path $work ^| Out-Null
echo($failed = $false
echo(try {
echo(    try {
echo(        Invoke-Certutil -Arguments @('-syncWithWU', $work^)
echo(    }
echo(    catch {
echo(        $failed = $true
echo(        Write-RescueLog -Level 'ERROR' -Message $_.Exception.Message
echo(    }
echo(    $sst = Join-Path $work 'authroot.sst'
echo(    try {
echo(        Invoke-Certutil -Arguments @('-generateSSTFromWU', $sst^)
echo(    }
echo(    catch {
echo(        $failed = $true
echo(        Write-RescueLog -Level 'ERROR' -Message $_.Exception.Message
echo(    }
echo(    foreach ($ctl in @('AuthRootWU', 'DisallowedWU'^)^) {
echo(        try {
echo(            Invoke-Certutil -Arguments @('-verifyCTL', $ctl, '-f'^)
echo(        }
echo(        catch {
echo(            $failed = $true
echo(            Write-RescueLog -Level 'ERROR' -Message $_.Exception.Message
echo(        }
echo(    }
echo(    try {
echo(        Invoke-Certutil -Arguments @('-urlcache', '*', 'delete'^)
echo(    }
echo(    catch {
echo(        $failed = $true
echo(        Write-RescueLog -Level 'ERROR' -Message $_.Exception.Message
echo(    }
echo(    try {
echo(        Invoke-Certutil -Arguments @('-PolicyCache', 'delete'^)
echo(    }
echo(    catch {
echo(        $failed = $true
echo(        Write-RescueLog -Level 'ERROR' -Message $_.Exception.Message
echo(    }
echo(    $certificates = @(Get-ChildItem -Path 'Cert:\LocalMachine\My' -ErrorAction SilentlyContinue ^| Where-Object { $_.HasPrivateKey }^)
echo(    if ($certificates.Count -eq 0^) {
echo(        Write-RescueLog -Level 'INFO' -Message 'No local-computer Personal certificates have a private key to repair.'
echo(    }
echo(    foreach ($certificate in $certificates^) {
echo(        try {
echo(            Invoke-Certutil -Arguments @('-repairstore', 'My', $certificate.Thumbprint^)
echo(        }
echo(        catch {
echo(            $failed = $true
echo(            Write-RescueLog -Level 'ERROR' -Message $_.Exception.Message
echo(        }
echo(    }
echo(}
echo(finally {
echo(    if (Test-Path -LiteralPath $work^) {
echo(        Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
echo(    }
echo(}
echo(Write-RescueLog -Level 'INFO' -Message (^"Log: {0}^" -f $script:RescueLog^)
echo(if ($failed^) { exit 1 }
echo(Write-RescueLog -Level 'OK' -Message 'Certificate repair finished.'
echo(exit 0
) > "%WR_PS1%"
if not exist "%WR_PS1%" (
    echo ERROR: Could not write the helper script.
    endlocal
    exit /b 1
)
endlocal
exit /b 0

:pause_end
timeout /t 10 /nobreak >nul 2>&1
if errorlevel 1 ping -n 11 127.0.0.1 >nul
exit /b 0

