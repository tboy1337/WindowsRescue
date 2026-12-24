@echo off
rem Purpose: refresh trust lists and repair certificate private-key links.
setlocal EnableExtensions DisableDelayedExpansion
set "ERRORLEVEL="
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" || exit /b 1
set "WR_SELF=%~f0"
if defined WINDOWSRESCUE_EXTRACT goto :extract
"%SystemRoot%\System32\fltmc.exe" >nul 2>&1
if not errorlevel 1 goto :admin_ok
"%SystemRoot%\System32\net.exe" session >nul 2>&1
if not errorlevel 1 goto :admin_ok
echo ERROR: Administrator privileges required.
exit /b 1

:admin_ok
call :resolve_powershell
if errorlevel 1 exit /b 1
call :stage_payload
if errorlevel 1 exit /b 1
call :extract_payload
if errorlevel 1 goto :failed_write
"%PSEXE%" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "%WR_PS1%"
set "RC=%ERRORLEVEL%"
goto :cleanup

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
# Download and verify Windows Update trust lists, request an update if the
# effective caches differ, and repair Personal-store key associations.
$ErrorActionPreference = 'Stop'

function Write-RescueLog {
    param([string]$Level, [string]$Message)
    $line = '{0} [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message
    Write-Host $line
    if ($script:RescueLog) {
        Add-Content -LiteralPath $script:RescueLog -Value $line -Encoding UTF8
    }
}

function Invoke-Certutil {
    param([Parameter(Mandatory)][string[]]$Arguments)
    $certutil = Join-Path $env:SystemRoot 'System32\certutil.exe'
    Write-RescueLog -Level 'INFO' -Message ("certutil {0}" -f ($Arguments -join ' '))
    & $certutil @Arguments | Out-Host
    $code = $LASTEXITCODE
    if ($code -ne 0) {
        $failure = [InvalidOperationException]::new(("certutil {0} failed with exit code {1}." -f ($Arguments -join ' '), $code))
        $failure.Data['CertutilExitCode'] = $code
        throw $failure
    }
}

function Update-EffectiveTrustList {
    param([string]$Work, [ValidateSet('AuthRootWU', 'DisallowedWU')][string]$List)
    if ($List -eq 'AuthRootWU') { $cab = 'authrootstl.cab'; $file = 'authroot.stl'; $value = 'EncodedCtl' }
    else { $cab = 'disallowedcertstl.cab'; $file = 'disallowedcert.stl'; $value = 'DisallowedCertEncodedCtl' }
    # expand.exe -F copies these cabinets onto themselves. extrac32 extracts the member.
    $extract = Join-Path $env:SystemRoot 'System32\extrac32.exe'
    & $extract '/Y' '/L' $Work (Join-Path $Work $cab) | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "Cannot extract $file from $cab (exit $LASTEXITCODE)." }
    if (-not (Test-Path -LiteralPath (Join-Path $Work $file))) { throw "Cannot extract $file from $cab." }
    $download = [IO.File]::ReadAllBytes((Join-Path $Work $file))
    if (-not $download.Length) { throw "Synchronized $file is empty." }
    $reference = [Convert]::ToBase64String($download)
    foreach ($attempt in 0, 1) {
        try {
            $effective = (Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\SystemCertificates\AuthRoot\AutoUpdate' -ErrorAction Stop).$value
        }
        catch [Management.Automation.ItemNotFoundException] { $effective = $null }
        if ($effective -is [byte[]] -and [Convert]::ToBase64String($effective) -ceq $reference) { return }
        if ($attempt -eq 0) {
            # Use the registry-backed verb, not AuthRootWU/DisallowedWU; let
            # Windows decide whether its policy allows a cache update.
            Invoke-Certutil -Arguments @('-f', '-verifyCTL', $List.Replace('WU', ''))
        }
    }
    throw "Effective $List does not match the synchronized list. Check the Windows automatic CTL updater and its policy."
}

function Invoke-CertificateRepair {
    $dir = Join-Path $env:SystemRoot 'Logs\WindowsRescue'
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    $script:RescueLog = Join-Path $dir ('certificates_{0}.log' -f (Get-Date -Format 'yyyyMMdd_HHmmss'))
    $work = Join-Path $dir ('windowsrescue_certs_{0}' -f [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $work | Out-Null
    $failed = $false
    $synced = $false
    try {
        try {
            Invoke-Certutil -Arguments @('-syncWithWU', $work)
            $synced = $true
        }
        catch {
            $failed = $true
            Write-RescueLog -Level 'ERROR' -Message $_.Exception.Message
        }
        $sst = Join-Path $work 'authroot.sst'
        try {
            Invoke-Certutil -Arguments @('-generateSSTFromWU', $sst)
        }
        catch {
            $failed = $true
            Write-RescueLog -Level 'ERROR' -Message $_.Exception.Message
        }
        foreach ($ctl in @('AuthRootWU', 'DisallowedWU')) {
            try {
                Invoke-Certutil -Arguments @('-f', '-verifyCTL', $ctl)
            }
            catch {
                $code = $_.Exception.Data['CertutilExitCode']
                # 0x80090008 is NTE_BAD_ALGID. This Windows build can reject newer
                # root-list algorithms even when the synchronized CTL is current.
                if ($code -eq -2146893816) {
                    Write-RescueLog -Level 'WARN' -Message ("Fresh {0} verification reported an unsupported algorithm on this Windows build: {1}" -f $ctl, $_.Exception.Message)
                }
                else {
                    $failed = $true
                    Write-RescueLog -Level 'ERROR' -Message ("Fresh {0} verification failed: {1}" -f $ctl, $_.Exception.Message)
                    try {
                        Invoke-Certutil -Arguments @('-verifyCTL', $ctl)
                        Write-RescueLog -Level 'INFO' -Message "Cached $ctl verified; freshness was not established."
                    }
                    catch { Write-RescueLog -Level 'WARN' -Message ("Cached {0} verification also failed: {1}" -f $ctl, $_.Exception.Message) }
                }
            }
            if ($synced) {
                try {
                    Update-EffectiveTrustList -Work $work -List $ctl
                    Write-RescueLog -Level 'OK' -Message "Effective $ctl matches the synchronized Windows Update list."
                }
                catch { $failed = $true; Write-RescueLog -Level 'ERROR' -Message $_.Exception.Message }
            }
        }
        # -urlcache and -PolicyCache deletion would discard unrelated cached data
        # and remove the offline fallback even when Windows Update was unavailable.
        $certificates = @(Get-ChildItem -Path 'Cert:\LocalMachine\My' -ErrorAction Stop | Where-Object { -not $_.HasPrivateKey })
        if ($certificates.Count -eq 0) {
            Write-RescueLog -Level 'INFO' -Message 'No local-computer Personal certificates are missing a private-key association.'
        }
        foreach ($certificate in $certificates) {
            try {
                Invoke-Certutil -Arguments @('-silent', '-repairstore', 'My', $certificate.Thumbprint)
            }
            catch {
                # NTE_NOT_FOUND from this per-certificate key search means no
                # matching key was found. Other provider/store errors matter.
                if ($_.Exception.Data['CertutilExitCode'] -eq -2146893807) {
                    Write-RescueLog -Level 'INFO' -Message "No matching private key found for $($certificate.Thumbprint); left unchanged."
                    continue
                }
                $failed = $true
                Write-RescueLog -Level 'ERROR' -Message $_.Exception.Message
            }
        }
    }
    catch {
        $failed = $true
        Write-RescueLog -Level 'ERROR' -Message ("Certificate inspection failed: {0}" -f $_.Exception.Message)
    }
    finally {
        if (Test-Path -LiteralPath $work) {
            try {
                Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction Stop
            }
            catch {
                $failed = $true
                Write-RescueLog -Level 'ERROR' -Message ("Could not remove scratch folder {0}: {1}" -f $work, $_.Exception.Message)
            }
        }
    }
    Write-RescueLog -Level 'INFO' -Message ("Log: {0}" -f $script:RescueLog)
    if ($failed) { return 1 }
    Write-RescueLog -Level 'OK' -Message 'Certificate repair finished.'
    return 0
}

if ($MyInvocation.InvocationName -ne '.') { exit (Invoke-CertificateRepair) }
