# Shared by WindowsRescue.Tests.ps1. Dot-source this inside a Pester BeforeAll.

function Get-RescueRoot {
    [CmdletBinding()]
    param()
    return (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
}

# Full decoded scripts live in powershell\. Paths that already name a folder
# (Misc\, ps\) stay relative to the repository root.
function Get-RescueScriptPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Name
    )

    $root = Get-RescueRoot
    if ([System.IO.Path]::GetFileName($Name) -eq $Name) {
        return (Join-Path (Join-Path $root 'powershell') $Name)
    }
    return (Join-Path $root $Name)
}

# Reads the PowerShell text of every -Command "..." in a batch file.
# cmd passes \" through to Windows PowerShell as a literal double quote.
function Get-EmbeddedCommandText {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$CommandPath
    )

    $text = [System.IO.File]::ReadAllText($CommandPath)
    $results = New-Object System.Collections.Generic.List[string]
    $marker = '-Command "'
    $quote = '"'
    $backslash = '\'
    $start = 0
    while (($index = $text.IndexOf($marker, $start, [System.StringComparison]::Ordinal)) -ge 0) {
        $cursor = $index + $marker.Length
        $builder = New-Object System.Text.StringBuilder
        $closed = $false
        while ($cursor -lt $text.Length) {
            $char = $text[$cursor]
            $escapedQuote = $char -eq $backslash -and ($cursor + 1) -lt $text.Length -and $text[$cursor + 1] -eq $quote
            if ($escapedQuote) {
                [void]$builder.Append($quote)
                $cursor += 2
                continue
            }
            if ($char -eq $quote) {
                $closed = $true
                break
            }
            [void]$builder.Append($char)
            $cursor++
        }
        if (-not $closed) {
            throw "Unclosed -Command string in $CommandPath."
        }
        $results.Add($builder.ToString())
        $start = $cursor + 1
    }
    return @($results.ToArray())
}

function Import-RescueScriptFunction {
    <#
    .SYNOPSIS
        Loads only the top-level functions from a rescue script.
    .NOTES
        The script body is not executed. Several scripts start a repair as soon
        as they are dot-sourced, and the tests must not do that.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Path,
        [Parameter(Mandatory)]
        [string]$Name
    )

    $parseErrors = $null
    $tokens = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$parseErrors)
    if (@($parseErrors).Count -gt 0) {
        throw "Could not parse ${Path}: $($parseErrors | Out-String)"
    }
    $definitions = @($ast.FindAll({
                param($node)
                $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Parent.Parent -eq $ast
            }, $true))
    if ($definitions.Count -eq 0) {
        throw "No top-level functions were found in $Path."
    }
    $body = ($definitions | ForEach-Object { $_.Extent.Text }) -join "`r`n`r`n"
    if (Get-Module -Name $Name) {
        Remove-Module -Name $Name -Force
    }
    $module = New-Module -Name $Name -ScriptBlock ([scriptblock]::Create($body))
    Import-Module -ModuleInfo $module -Force -Global -DisableNameChecking
    return $Name
}

function Set-RescueCommand {
    <#
    .SYNOPSIS
        Replaces a command inside a loaded rescue module.
    .NOTES
        Module functions look up commands in the module first. A function placed
        there hides the real cmdlet, so a test cannot start a service or defrag
        a disk when the stub is in place.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$ModuleName,
        [Parameter(Mandatory)]
        [string]$CommandName,
        [Parameter(Mandatory)]
        [scriptblock]$Body
    )

    $module = Get-Module -Name $ModuleName
    # script: keeps the stub after this block returns. A function defined in the
    # block's own scope disappears, and the real cmdlet would run.
    & $module { param($CommandName, $Body) Set-Item -Path "function:script:$CommandName" -Value $Body } $CommandName $Body
}

function Set-RescueScriptVariable {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$ModuleName,
        [Parameter(Mandatory)]
        [string]$VariableName,
        [Parameter(Mandatory)]
        $Value
    )

    $module = Get-Module -Name $ModuleName
    & $module { param($VariableName, $Value) Set-Variable -Name $VariableName -Value $Value -Scope Script } $VariableName $Value
}

function Invoke-RescueInline {
    <#
    .SYNOPSIS
        Runs an extracted -Command script without letting exit close the test host.
    .NOTES
        Prelude functions are defined in the same module as the script, so they
        hide the real cmdlets. exit N is turned into return N for that reason.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Path,
        [scriptblock]$Prelude = {}
    )

    $text = [System.IO.File]::ReadAllText($Path)
    $text = $text.Replace('exit $LASTEXITCODE', 'return $LASTEXITCODE')
    $text = [regex]::Replace($text, '(?<![\w-])exit\s+(\d+)', 'return $1')
    $name = 'RescueInline_' + [guid]::NewGuid().ToString('N')
    $combined = @(
        $Prelude.ToString()
        'function Invoke-RescueInlineBody {'
        $text
        '}'
    ) -join "`r`n"
    $module = New-Module -Name $name -ScriptBlock ([scriptblock]::Create($combined))
    Import-Module -ModuleInfo $module -Force -Global -DisableNameChecking
    try {
        return (& (Get-Module -Name $name) { Invoke-RescueInlineBody })
    }
    finally {
        Remove-Module -Name $name -Force -ErrorAction SilentlyContinue
    }
}
