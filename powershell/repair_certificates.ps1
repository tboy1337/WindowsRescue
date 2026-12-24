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
