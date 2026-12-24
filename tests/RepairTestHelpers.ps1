# Shared by the Pester suites; discovery functions do not execute batch files.

function Get-RescueRoot {
    [CmdletBinding()]
    param()
    return (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
}

# Full decoded scripts live in powershell\. A path that already names a folder
# stays relative to the repository root.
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

    # A decoded PowerShell program may itself contain '-Command'. Only the
    # batch launcher is part of the inline-command inventory.
    $text = ([System.IO.File]::ReadAllText($CommandPath) -split '(?im)^:WR_PAYLOAD\s*$', 2)[0]
    $results = New-Object System.Collections.Generic.List[string]
    $marker = [regex]'(?i)(?<!\S)-(?:Command|c)\b[ \t]*'
    $quote = '"'
    $backslash = '\'
    $start = 0
    while (($match = $marker.Match($text, $start)).Success) {
        $cursor = $match.Index + $match.Length
        if ($cursor -ge $text.Length -or $text[$cursor] -ne $quote) {
            throw "Unquoted inline -Command in $CommandPath; cannot compare its mirror."
        }
        $cursor++
        $builder = New-Object System.Text.StringBuilder
        $closed = $false
        while ($cursor -lt $text.Length) {
            $char = $text[$cursor]
            if ($char -in "`r", "`n") { break }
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

function Get-RescuePayloadPair {
    param([string]$Root = (Get-RescueRoot))
    # Discover from both directions. Removing an extraction gate or introducing
    # a decoded file without a standalone launcher must not shrink coverage.
    $inventory = @{}
    foreach ($cmd in Get-ChildItem -LiteralPath $Root -File -Recurse -Filter '*.cmd') {
        $text = [IO.File]::ReadAllText($cmd.FullName)
        if ($text -notmatch '(?im)^:WR_PAYLOAD\s*$|WINDOWSRESCUE_EXTRACT') { continue }
        $relative = $cmd.FullName.Substring($Root.Length + 1)
        $inventory[$relative] = $true
    }
    # Decoded copies live only in powershell\. A Misc launcher pairs with
    # powershell\<leaf>.ps1 so a same-named root script is not invented.
    $sources = @(Get-ChildItem (Join-Path $Root 'powershell') -Recurse -File -Filter '*.ps1')
    foreach ($source in $sources) {
        $leaf = [IO.Path]::GetFileName([IO.Path]::ChangeExtension($source.Name, '.cmd'))
        $miscLauncher = Join-Path 'Misc' $leaf
        if (Test-Path -LiteralPath (Join-Path $Root $miscLauncher)) {
            $inventory[$miscLauncher] = $true
        } else {
            $inventory[$leaf] = $true
        }
    }
    foreach ($relative in $inventory.Keys | Sort-Object) {
        $ps1 = Join-Path 'powershell' ([IO.Path]::GetFileName([IO.Path]::ChangeExtension($relative, '.ps1')))
        @{ Name = $relative; Command = Join-Path $Root $relative; Copy = Join-Path $Root $ps1 }
    }
}

function Get-RescueExtractorText {
    [CmdletBinding()]
    param()
    $path = Join-Path (Get-RescueRoot) 'ps\Export-RescuePayload.ps1'
    return [IO.File]::ReadAllText($path).TrimEnd("`r", "`n")
}

function Assert-RescueExtractionBranch {
    param([Parameter(Mandatory)][string]$Text)
    if ($Text -notmatch "`r`n") { throw 'Launcher must use CRLF line endings.' }
    if ($Text -match '(?<!\r)\n') { throw 'Launcher contains a bare LF.' }
    $text = $Text.Replace("`r`n", "`n")
    if ($text -match '(?m)^echo\(') { throw 'Echo writers are not allowed.' }
    $gate = 'if defined WINDOWSRESCUE_EXTRACT goto :extract'
    $parts = [regex]::Split($text, "(?m)^$gate`$")
    if ($parts.Count -ne 2) { throw 'Missing or ambiguous extraction gate.' }
    if ($parts[0] -match '(?im)call :(?:stage_payload|extract_payload|resolve_powershell)') {
        throw 'Staging or extraction is reachable before the extraction gate.'
    }
    foreach ($label in ':extract', ':extract_payload', ':WR_PAYLOAD') {
        if ([regex]::Matches($text, "(?im)^[ \t]*$([regex]::Escape($label))\b").Count -ne 1) {
            throw "Ambiguous extraction label $label."
        }
    }
    $marker = "`n:WR_PAYLOAD`n"
    $markerAt = $text.LastIndexOf($marker, [StringComparison]::Ordinal)
    if ($markerAt -lt 0) { throw 'Missing payload marker.' }
    $launcher = $text.Substring(0, $markerAt + 1)
    if ($launcher -notmatch '(?m)^exit /b') { throw 'Launcher must exit before the payload marker.' }
    if ($launcher -notmatch '-ExecutionPolicy RemoteSigned -File "%WR_PS1%"') {
        throw 'Launcher must run the staged payload with -File and RemoteSigned.'
    }
    $extractAt = $launcher.IndexOf("`n:extract`n", [StringComparison]::Ordinal)
    if ($extractAt -lt 0) { throw 'Missing extraction label.' }
    $extract = $launcher.Substring($extractAt + 1)
    $extractor = Get-RescueExtractorText
    $extractLayout = '\A:extract\nrem The extraction gate requires this caller-supplied path\.\nrem LINT:IGNORE E006\nset "WR_PS1=%WINDOWSRESCUE_EXTRACT%"\nset "WR_DIR="\ncall :resolve_powershell\nif errorlevel 1 exit /b 1\ncall :extract_payload\nexit /b %ERRORLEVEL%\n'
    if ($extract -cnotmatch $extractLayout) { throw 'Unreviewed extraction dispatcher.' }
    if ($launcher.IndexOf($extractor, [StringComparison]::Ordinal) -lt 0) {
        throw 'Launcher extractor does not match ps\Export-RescuePayload.ps1.'
    }
    $gateAt = $text.IndexOf($gate, [StringComparison]::Ordinal)
    $adminMatch = [regex]::Match($text, '(?im)^(?:fltmc |"%SystemRoot%\\System32\\fltmc\.exe"|net session |"%SystemRoot%\\System32\\net\.exe" session|:admin_ok|:check_admin)')
    if ($adminMatch.Success -and $gateAt -gt $adminMatch.Index) {
        throw 'Extraction gate must run before admin checks.'
    }
}

function Invoke-RescueTestProcess {
    param([string]$File, [string]$Arguments, [string]$Directory, [hashtable]$Environment = @{})
    $process = [Diagnostics.Process]::new()
    try {
        $info = $process.StartInfo
        $info.FileName = $File
        $info.Arguments = $Arguments
        $info.WorkingDirectory = $Directory
        $info.UseShellExecute = $false
        $info.CreateNoWindow = $true
        $info.RedirectStandardInput = $true
        foreach ($key in $Environment.Keys) { $info.EnvironmentVariables[$key] = $Environment[$key] }
        [void]$process.Start()
        $process.StandardInput.Close()
        if (-not $process.WaitForExit(15000)) { $process.Kill(); throw "Timeout running $File" }
        return $process.ExitCode
    }
    finally { $process.Dispose() }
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
    $ast = [scriptblock]::Create($text).Ast
    $exits = $ast.FindAll({ param($n) $n -is [Management.Automation.Language.ExitStatementAst] }, $true)
    foreach ($node in ($exits | Sort-Object { $_.Extent.StartOffset } -Descending)) {
        $text = $text.Remove($node.Extent.StartOffset, 4).Insert($node.Extent.StartOffset, 'return')
    }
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
