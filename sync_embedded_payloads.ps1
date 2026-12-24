# Copy each decoded powershell\*.ps1 payload into its standalone .cmd launcher.
# The .cmd remains the shipped artifact. The .ps1 copies exist for tests and
# PSScriptAnalyzer. This script does not execute any payload.
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$marker = [Text.Encoding]::ASCII.GetBytes("`r`n:WR_PAYLOAD`r`n")
$payloadDir = Join-Path $root 'powershell'

function Get-LauncherPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Leaf
    )

    $misc = Join-Path $root (Join-Path 'Misc' $Leaf)
    if (Test-Path -LiteralPath $misc) {
        Write-Verbose ("Using Misc launcher {0}" -f $misc)
        return $misc
    }
    $rootLauncher = Join-Path $root $Leaf
    Write-Verbose ("Using root launcher {0}" -f $rootLauncher)
    return $rootLauncher
}

function Find-MarkerOffset {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [byte[]]$Bytes
    )

    $found = -1
    for ($i = 0; $i -le ($Bytes.Length - $marker.Length); $i++) {
        $ok = $true
        for ($j = 0; $j -lt $marker.Length; $j++) {
            if ($Bytes[$i + $j] -ne $marker[$j]) {
                $ok = $false
                break
            }
        }
        if ($ok) { $found = $i }
    }
    return $found
}

Write-Verbose ("Synchronizing payloads from {0}" -f $payloadDir)
$updated = 0
foreach ($source in Get-ChildItem -LiteralPath $payloadDir -Filter '*.ps1' -File) {
    $leaf = [IO.Path]::ChangeExtension($source.Name, '.cmd')
    $launcher = Get-LauncherPath -Leaf $leaf
    if (-not (Test-Path -LiteralPath $launcher)) {
        throw "No launcher found for $($source.Name)."
    }
    $cmdBytes = [IO.File]::ReadAllBytes($launcher)
    $offset = Find-MarkerOffset -Bytes $cmdBytes
    if ($offset -lt 0) {
        throw "Launcher is missing :WR_PAYLOAD: $launcher"
    }
    $payload = [IO.File]::ReadAllBytes($source.FullName)
    $prefixLength = $offset + $marker.Length
    $combined = New-Object byte[] ($prefixLength + $payload.Length)
    [Array]::Copy($cmdBytes, 0, $combined, 0, $prefixLength)
    [Array]::Copy($payload, 0, $combined, $prefixLength, $payload.Length)
    [IO.File]::WriteAllBytes($launcher, $combined)
    $updated++
    Write-Output ("Updated {0}" -f $launcher)
}

Write-Output ("Synchronized {0} payload(s)." -f $updated)
