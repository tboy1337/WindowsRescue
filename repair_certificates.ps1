# Refresh the certificate trust lists from Windows Update and repair private-key
# links in the local computer Personal store. certutil verbs are used with the
# arguments documented by Microsoft.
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
    & $certutil @Arguments
    $code = $LASTEXITCODE
    if ($code -ne 0) {
        throw ("certutil {0} failed with exit code {1}." -f ($Arguments -join ' '), $code)
    }
}

$dir = Join-Path $env:SystemRoot 'Logs\WindowsRescue'
if (-not (Test-Path -LiteralPath $dir)) {
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
}
$script:RescueLog = Join-Path $dir ('certificates_{0}.log' -f (Get-Date -Format 'yyyyMMdd_HHmmss'))
$work = Join-Path $env:TEMP ('windowsrescue_certs_{0}' -f [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $work | Out-Null
$failed = $false
try {
    try {
        Invoke-Certutil -Arguments @('-syncWithWU', $work)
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
            Invoke-Certutil -Arguments @('-verifyCTL', $ctl, '-f')
        }
        catch {
            $failed = $true
            Write-RescueLog -Level 'ERROR' -Message $_.Exception.Message
        }
    }
    try {
        Invoke-Certutil -Arguments @('-urlcache', '*', 'delete')
    }
    catch {
        $failed = $true
        Write-RescueLog -Level 'ERROR' -Message $_.Exception.Message
    }
    try {
        Invoke-Certutil -Arguments @('-PolicyCache', 'delete')
    }
    catch {
        $failed = $true
        Write-RescueLog -Level 'ERROR' -Message $_.Exception.Message
    }
    $certificates = @(Get-ChildItem -Path 'Cert:\LocalMachine\My' -ErrorAction SilentlyContinue | Where-Object { $_.HasPrivateKey })
    if ($certificates.Count -eq 0) {
        Write-RescueLog -Level 'INFO' -Message 'No local-computer Personal certificates have a private key to repair.'
    }
    foreach ($certificate in $certificates) {
        try {
            Invoke-Certutil -Arguments @('-repairstore', 'My', $certificate.Thumbprint)
        }
        catch {
            $failed = $true
            Write-RescueLog -Level 'ERROR' -Message $_.Exception.Message
        }
    }
}
finally {
    if (Test-Path -LiteralPath $work) {
        Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
    }
}
Write-RescueLog -Level 'INFO' -Message ("Log: {0}" -f $script:RescueLog)
if ($failed) { exit 1 }
Write-RescueLog -Level 'OK' -Message 'Certificate repair finished.'
exit 0
