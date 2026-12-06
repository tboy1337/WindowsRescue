@echo off
rem Purpose: refresh trust lists and repair certificate private-key links.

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


if not defined WINDOWSRESCUE_EXTRACT set "WINDOWSRESCUE_EXTRACT="
    set "WR_RAND=%RANDOM%"
    set "WR_PS1=%TEMP%\windowsrescue_certs_%WR_RAND%_%RANDOM%.ps1"
    if defined WINDOWSRESCUE_EXTRACT set "WR_PS1=%WINDOWSRESCUE_EXTRACT%"
call :write_ps1
if errorlevel 1 exit /b 1
if defined WINDOWSRESCUE_EXTRACT exit /b 0

"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "%WR_PS1%"
set "RC=%ERRORLEVEL%"
del /f /q "%WR_PS1%" >nul 2>&1
if errorlevel 1 echo Warning: the previous command failed.
call :pause_end
exit /b %RC%

rem Subroutine :write_ps1.
:write_ps1
(
echo(# Refresh the certificate trust lists from Windows Update and repair private-key&rem a >
echo(# links in the local computer Personal store. certutil verbs are used with the&rem b >
echo(# arguments documented by Microsoft.&rem c >
echo($ErrorActionPreference = 'Stop'&rem d >
echo(&rem e >
echo(function Write-RescueLog {&rem f >
echo(    param^([string]$Level, [string]$Message^)&rem g >
echo(    $line = '{0} [{1}] {2}' -f ^(Get-Date -Format 'yyyy-MM-dd HH:mm:ss'^), $Level, $Message&rem h >
echo(    Write-Host $line&rem i >
echo(    if ^($script:RescueLog^) {&rem j >
echo(        Add-Content -LiteralPath $script:RescueLog -Value $line -Encoding UTF8&rem k >
echo(    }&rem l >
echo(}&rem m >
echo(&rem n >
echo(function Invoke-Certutil {&rem o >
echo(    param^([Parameter^(Mandatory^)][string[]]$Arguments^)&rem p >
echo(    $certutil = Join-Path $env:SystemRoot 'System32\certutil.exe'&rem q >
echo(    Write-RescueLog -Level 'INFO' -Message ^(^"certutil {0}^" -f ^($Arguments -join ' '^)^)&rem r >
echo(    ^& $certutil @Arguments&rem s >
echo(    $code = $LASTEXITCODE&rem t >
echo(    if ^($code -ne 0^) {&rem u >
echo(        throw ^(^"certutil {0} failed with exit code {1}.^" -f ^($Arguments -join ' '^), $code^)&rem v >
echo(    }&rem w >
echo(}&rem x >
echo(&rem y >
echo($dir = Join-Path $env:SystemRoot 'Logs\WindowsRescue'&rem z >
echo(if ^(-not ^(Test-Path -LiteralPath $dir^)^) {&rem aa >
echo(    New-Item -ItemType Directory -Path $dir -Force ^| Out-Null&rem ab >
echo(}&rem ac >
echo($script:RescueLog = Join-Path $dir ^('certificates_{0}.log' -f ^(Get-Date -Format 'yyyyMMdd_HHmmss'^)^)&rem ad >
echo($work = Join-Path $env:TEMP ^('windowsrescue_certs_{0}' -f [guid]::NewGuid^(^).ToString^('N'^)^)&rem ae >
echo(New-Item -ItemType Directory -Path $work ^| Out-Null&rem af >
echo($failed = $false&rem ag >
echo(try {&rem ah >
echo(    try {&rem ai >
echo(        Invoke-Certutil -Arguments @^('-syncWithWU', $work^)&rem aj >
echo(    }&rem ak >
echo(    catch {&rem al >
echo(        $failed = $true&rem am >
echo(        Write-RescueLog -Level 'ERROR' -Message $_.Exception.Message&rem an >
echo(    }&rem ao >
echo(    $sst = Join-Path $work 'authroot.sst'&rem ap >
echo(    try {&rem aq >
echo(        Invoke-Certutil -Arguments @^('-generateSSTFromWU', $sst^)&rem ar >
echo(    }&rem as >
echo(    catch {&rem at >
echo(        $failed = $true&rem au >
echo(        Write-RescueLog -Level 'ERROR' -Message $_.Exception.Message&rem av >
echo(    }&rem aw >
echo(    foreach ^($ctl in @^('AuthRootWU', 'DisallowedWU'^)^) {&rem ax >
echo(        try {&rem ay >
echo(            Invoke-Certutil -Arguments @^('-verifyCTL', $ctl, '-f'^)&rem az >
echo(        }&rem ba >
echo(        catch {&rem bb >
echo(            $failed = $true&rem bc >
echo(            Write-RescueLog -Level 'ERROR' -Message $_.Exception.Message&rem bd >
echo(        }&rem be >
echo(    }&rem bf >
echo(    try {&rem bg >
echo(        Invoke-Certutil -Arguments @^('-urlcache', '*', 'delete'^)&rem bh >
echo(    }&rem bi >
echo(    catch {&rem bj >
echo(        $failed = $true&rem bk >
echo(        Write-RescueLog -Level 'ERROR' -Message $_.Exception.Message&rem bl >
echo(    }&rem bm >
echo(    try {&rem bn >
echo(        Invoke-Certutil -Arguments @^('-PolicyCache', 'delete'^)&rem bo >
echo(    }&rem bp >
echo(    catch {&rem bq >
echo(        $failed = $true&rem br >
echo(        Write-RescueLog -Level 'ERROR' -Message $_.Exception.Message&rem bs >
echo(    }&rem bt >
echo(    $certificates = @^(Get-ChildItem -Path 'Cert:\LocalMachine\My' -ErrorAction SilentlyContinue ^| Where-Object { $_.HasPrivateKey }^)&rem bu >
echo(    if ^($certificates.Count -eq 0^) {&rem bv >
echo(        Write-RescueLog -Level 'INFO' -Message 'No local-computer Personal certificates have a private key to repair.'&rem bw >
echo(    }&rem bx >
echo(    foreach ^($certificate in $certificates^) {&rem by >
echo(        try {&rem bz >
echo(            Invoke-Certutil -Arguments @^('-repairstore', 'My', $certificate.Thumbprint^)&rem ca >
echo(        }&rem cb >
echo(        catch {&rem cc >
echo(            $failed = $true&rem cd >
echo(            Write-RescueLog -Level 'ERROR' -Message $_.Exception.Message&rem ce >
echo(        }&rem cf >
echo(    }&rem cg >
echo(}&rem ch >
echo(finally {&rem ci >
echo(    if ^(Test-Path -LiteralPath $work^) {&rem cj >
echo(        Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue&rem ck >
echo(    }&rem cl >
echo(}&rem cm >
echo(Write-RescueLog -Level 'INFO' -Message ^(^"Log: {0}^" -f $script:RescueLog^)&rem cn >
echo(if ^($failed^) { exit 1 }&rem co >
echo(Write-RescueLog -Level 'OK' -Message 'Certificate repair finished.'&rem cp >
echo(exit 0&rem cq >
) > "%WR_PS1%"
if not exist "%WR_PS1%" (
    echo ERROR: Could not write the helper script.
    exit /b 1
)
exit /b 0

rem Subroutine :pause_end.
:pause_end
timeout /t 10 /nobreak >nul 2>&1
if errorlevel 1 ping -n 11 127.0.0.1 >nul
exit /b 0

