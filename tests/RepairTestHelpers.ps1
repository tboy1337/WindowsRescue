# Shared by WindowsRescue.Tests.ps1. Dot-source this inside a Pester BeforeAll.
function Export-RescueScript {
    param(
        [Parameter(Mandatory)][string]$CommandPath,
        [Parameter(Mandatory)][string]$Name
    )
    $out = Join-Path $TestDrive "$Name.ps1"
    $previous = $env:WINDOWSRESCUE_EXTRACT
    $env:WINDOWSRESCUE_EXTRACT = $out
    try {
        & "$env:SystemRoot\System32\cmd.exe" /c $CommandPath
        if ($LASTEXITCODE -ne 0) {
            throw "Extracting $CommandPath failed with exit code $LASTEXITCODE."
        }
    }
    finally {
        if ($null -eq $previous) {
            Remove-Item Env:WINDOWSRESCUE_EXTRACT -ErrorAction SilentlyContinue
        }
        else {
            $env:WINDOWSRESCUE_EXTRACT = $previous
        }
    }
    return $out
}
