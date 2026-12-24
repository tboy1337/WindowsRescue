@echo off
rem Purpose: refresh trust lists and repair certificate private-key links.
setlocal EnableExtensions DisableDelayedExpansion
set "ERRORLEVEL="
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" || exit /b 1
if defined WINDOWSRESCUE_EXTRACT goto :extract
"%SystemRoot%\System32\fltmc.exe" >nul 2>&1
if not errorlevel 1 goto :admin_ok
"%SystemRoot%\System32\net.exe" session >nul 2>&1
if not errorlevel 1 goto :admin_ok
echo ERROR: Administrator privileges required.
exit /b 1

:admin_ok
rem Never execute an elevated helper from %TEMP%.
set "WR_BASE=%SystemRoot%\Logs"

:stage
set "WR_DIR=%WR_BASE%\WindowsRescue_stage_%RANDOM%_%RANDOM%"
md "%WR_DIR%" || exit /b 1
set "WR_PS1=%WR_DIR%\run.ps1"
call :write_ps1
if errorlevel 1 goto :failed_write
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "%WR_PS1%"
set "RC=%ERRORLEVEL%"
goto :cleanup

:failed_write
set "RC=1"

:cleanup
if exist "%WR_PS1%" del /f /q "%WR_PS1%"
rd "%WR_DIR%" || exit /b 1
exit /b %RC%

:extract
rem The extraction gate requires this caller-supplied path.
rem LINT:IGNORE E006
set "WR_PS1=%WINDOWSRESCUE_EXTRACT%"
goto :write_ps1

rem Write the embedded PowerShell script to WR_PS1 and return its write status.
:write_ps1
(
echo(# Download and verify Windows Update trust lists, request an update if the
echo(# effective caches differ, and repair Personal-store key associations.
echo($ErrorActionPreference = 'Stop'
echo(
echo(function Write-RescueLog {
echo(    param^([string]$Level, [string]$Message^)
echo(    $line = '{0} [{1}] {2}' -f ^(Get-Date -Format 'yyyy-MM-dd HH:mm:ss'^), $Level, $Message
echo(    Write-Host $line
echo(    if ^($script:RescueLog^) {
echo(        Add-Content -LiteralPath $script:RescueLog -Value $line -Encoding UTF8
echo(    }
echo(}
echo(
echo(function Invoke-Certutil {
echo(    param^([Parameter^(Mandatory^)][string[]]$Arguments^)
echo(    $certutil = Join-Path $env:SystemRoot 'System32\certutil.exe'
echo(    Write-RescueLog -Level 'INFO' -Message ^(^"certutil {0}^" -f ^($Arguments -join ' '^)^)
echo(    ^& $certutil @Arguments ^| Out-Host
echo(    $code = $LASTEXITCODE
echo(    if ^($code -ne 0^) {
echo(        $failure = [InvalidOperationException]::new^(^(^"certutil {0} failed with exit code {1}.^" -f ^($Arguments -join ' '^), $code^)^)
echo(        $failure.Data['CertutilExitCode'] = $code
echo(        throw $failure
echo(    }
echo(}
echo(
echo(function Update-EffectiveTrustList {
echo(    param^([string]$Work, [ValidateSet^('AuthRootWU', 'DisallowedWU'^)][string]$List^)
echo(    if ^($List -eq 'AuthRootWU'^) { $cab = 'authrootstl.cab'; $file = 'authroot.stl'; $value = 'EncodedCtl' }
echo(    else { $cab = 'disallowedcertstl.cab'; $file = 'disallowedcert.stl'; $value = 'DisallowedCertEncodedCtl' }
echo(    # expand.exe -F copies these cabinets onto themselves. extrac32 extracts the member.
echo(    $extract = Join-Path $env:SystemRoot 'System32\extrac32.exe'
echo(    ^& $extract '/Y' '/L' $Work ^(Join-Path $Work $cab^) ^| Out-Host
echo(    if ^($LASTEXITCODE -ne 0^) { throw ^"Cannot extract $file from $cab ^(exit $LASTEXITCODE^).^" }
echo(    if ^(-not ^(Test-Path -LiteralPath ^(Join-Path $Work $file^)^)^) { throw ^"Cannot extract $file from $cab.^" }
echo(    $download = [IO.File]::ReadAllBytes^(^(Join-Path $Work $file^)^)
echo(    if ^(-not $download.Length^) { throw ^"Synchronized $file is empty.^" }
echo(    $reference = [Convert]::ToBase64String^($download^)
echo(    foreach ^($attempt in 0, 1^) {
echo(        try {
echo(            $effective = ^(Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\SystemCertificates\AuthRoot\AutoUpdate' -ErrorAction Stop^).$value
echo(        }
echo(        catch [Management.Automation.ItemNotFoundException] { $effective = $null }
echo(        if ^($effective -is [byte[]] -and [Convert]::ToBase64String^($effective^) -ceq $reference^) { return }
echo(        if ^($attempt -eq 0^) {
echo(            # Use the registry-backed verb, not AuthRootWU/DisallowedWU; let
echo(            # Windows decide whether its policy allows a cache update.
echo(            Invoke-Certutil -Arguments @^('-f', '-verifyCTL', $List.Replace^('WU', ''^)^)
echo(        }
echo(    }
echo(    throw ^"Effective $List does not match the synchronized list. Check the Windows automatic CTL updater and its policy.^"
echo(}
echo(
echo(function Invoke-CertificateRepair {
echo(    $dir = Join-Path $env:SystemRoot 'Logs\WindowsRescue'
echo(    if ^(-not ^(Test-Path -LiteralPath $dir^)^) {
echo(        New-Item -ItemType Directory -Path $dir -Force ^| Out-Null
echo(    }
echo(    $script:RescueLog = Join-Path $dir ^('certificates_{0}.log' -f ^(Get-Date -Format 'yyyyMMdd_HHmmss'^)^)
echo(    $work = Join-Path $dir ^('windowsrescue_certs_{0}' -f [guid]::NewGuid^(^).ToString^('N'^)^)
echo(    New-Item -ItemType Directory -Path $work ^| Out-Null
echo(    $failed = $false
echo(    $synced = $false
echo(    try {
echo(        try {
echo(            Invoke-Certutil -Arguments @^('-syncWithWU', $work^)
echo(            $synced = $true
echo(        }
echo(        catch {
echo(            $failed = $true
echo(            Write-RescueLog -Level 'ERROR' -Message $_.Exception.Message
echo(        }
echo(        $sst = Join-Path $work 'authroot.sst'
echo(        try {
echo(            Invoke-Certutil -Arguments @^('-generateSSTFromWU', $sst^)
echo(        }
echo(        catch {
echo(            $failed = $true
echo(            Write-RescueLog -Level 'ERROR' -Message $_.Exception.Message
echo(        }
echo(        foreach ^($ctl in @^('AuthRootWU', 'DisallowedWU'^)^) {
echo(            try {
echo(                Invoke-Certutil -Arguments @^('-f', '-verifyCTL', $ctl^)
echo(            }
echo(            catch {
echo(                $code = $_.Exception.Data['CertutilExitCode']
echo(                # 0x80090008 is NTE_BAD_ALGID. This Windows build can reject newer
echo(                # root-list algorithms even when the synchronized CTL is current.
echo(                if ^($code -eq -2146893816^) {
echo(                    Write-RescueLog -Level 'WARN' -Message ^(^"Fresh {0} verification reported an unsupported algorithm on this Windows build: {1}^" -f $ctl, $_.Exception.Message^)
echo(                }
echo(                else {
echo(                    $failed = $true
echo(                    Write-RescueLog -Level 'ERROR' -Message ^(^"Fresh {0} verification failed: {1}^" -f $ctl, $_.Exception.Message^)
echo(                    try {
echo(                        Invoke-Certutil -Arguments @^('-verifyCTL', $ctl^)
echo(                        Write-RescueLog -Level 'INFO' -Message ^"Cached $ctl verified; freshness was not established.^"
echo(                    }
echo(                    catch { Write-RescueLog -Level 'WARN' -Message ^(^"Cached {0} verification also failed: {1}^" -f $ctl, $_.Exception.Message^) }
echo(                }
echo(            }
echo(            if ^($synced^) {
echo(                try {
echo(                    Update-EffectiveTrustList -Work $work -List $ctl
echo(                    Write-RescueLog -Level 'OK' -Message ^"Effective $ctl matches the synchronized Windows Update list.^"
echo(                }
echo(                catch { $failed = $true; Write-RescueLog -Level 'ERROR' -Message $_.Exception.Message }
echo(            }
echo(        }
echo(        # -urlcache and -PolicyCache deletion would discard unrelated cached data
echo(        # and remove the offline fallback even when Windows Update was unavailable.
echo(        $certificates = @^(Get-ChildItem -Path 'Cert:\LocalMachine\My' -ErrorAction Stop ^| Where-Object { -not $_.HasPrivateKey }^)
echo(        if ^($certificates.Count -eq 0^) {
echo(            Write-RescueLog -Level 'INFO' -Message 'No local-computer Personal certificates are missing a private-key association.'
echo(        }
echo(        foreach ^($certificate in $certificates^) {
echo(            try {
echo(                Invoke-Certutil -Arguments @^('-silent', '-repairstore', 'My', $certificate.Thumbprint^)
echo(            }
echo(            catch {
echo(                # NTE_NOT_FOUND from this per-certificate key search means no
echo(                # matching key was found. Other provider/store errors matter.
echo(                if ^($_.Exception.Data['CertutilExitCode'] -eq -2146893807^) {
echo(                    Write-RescueLog -Level 'INFO' -Message ^"No matching private key found for $^($certificate.Thumbprint^); left unchanged.^"
echo(                    continue
echo(                }
echo(                $failed = $true
echo(                Write-RescueLog -Level 'ERROR' -Message $_.Exception.Message
echo(            }
echo(        }
echo(    }
echo(    catch {
echo(        $failed = $true
echo(        Write-RescueLog -Level 'ERROR' -Message ^(^"Certificate inspection failed: {0}^" -f $_.Exception.Message^)
echo(    }
echo(    finally {
echo(        if ^(Test-Path -LiteralPath $work^) {
echo(            try {
echo(                Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction Stop
echo(            }
echo(            catch {
echo(                $failed = $true
echo(                Write-RescueLog -Level 'ERROR' -Message ^(^"Could not remove scratch folder {0}: {1}^" -f $work, $_.Exception.Message^)
echo(            }
echo(        }
echo(    }
echo(    Write-RescueLog -Level 'INFO' -Message ^(^"Log: {0}^" -f $script:RescueLog^)
echo(    if ^($failed^) { return 1 }
echo(    Write-RescueLog -Level 'OK' -Message 'Certificate repair finished.'
echo(    return 0
echo(}
echo(
echo(if ^($MyInvocation.InvocationName -ne '.'^) { exit ^(Invoke-CertificateRepair^) }
) > "%WR_PS1%" || exit /b 1
exit /b 0
