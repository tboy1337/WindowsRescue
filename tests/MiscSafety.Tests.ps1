BeforeAll {
    . (Join-Path $PSScriptRoot 'RepairTestHelpers.ps1')
    $script:Root = Get-RescueRoot
    $script:Misc = Join-Path $script:Root 'Misc'
    . (Join-Path $script:Root 'powershell\get_system_info.ps1')
    . (Join-Path $script:Root 'powershell\WiFiPasswords.ps1')
    . (Join-Path $script:Root 'powershell\print_queue_viewer.ps1')
}

Describe 'System report privacy and publication' {
    BeforeAll {
        function Get-PhysicalDisk { throw 'Unexpected disk access' }
        function Get-CimInstance { param($ClassName) throw "Unexpected CIM access: $ClassName" }
        function Start-Process {
            param($FilePath,$ArgumentList,[switch]$Wait,[switch]$PassThru,$WindowStyle)
            throw "Unexpected process: $FilePath $ArgumentList $Wait $PassThru $WindowStyle"
        }
    }
    BeforeEach {
        Mock Get-CimInstance {
            [pscustomobject]@{
                Manufacturer = 'Fixture'; Name = $(if ($ClassName -eq 'Win32_ComputerSystem') { 'PRIVATE-HOST' } else { 'Fixture device' })
                Domain = 'PRIVATE-DOMAIN'; SerialNumber = 'PRIVATE-SERIAL'
                MACAddress = 'PRIVATE-MAC'; PhysicalAdapter = $true
            }
        }
        Mock Get-PhysicalDisk {}
        Mock Start-Process {
            $ArgumentList | Should -Match '^/t "([^"]+)"$'
            $temporary = [regex]::Match($ArgumentList, '^/t "([^"]+)"$').Groups[1].Value
            [IO.File]::WriteAllText($temporary, 'Dedicated Memory: 8192 MB')
            [pscustomobject]@{ ExitCode = 0 }
        }
    }

    It 'writes complete separated sections, without persistent machine identifiers' {
        $out = Join-Path $TestDrive '[report folder]\report.txt'
        Write-SystemReport $out
        $text = [IO.File]::ReadAllText($out)
        $text | Should -Match '(?m)^=== Network adapters ==='
        $text | Should -Match 'Dedicated memory \(GB\): 8'
        $text | Should -Match '\r?\n\r?\n'
        $text | Should -Not -Match 'PRIVATE-'
    }

    It 'replaces a previous report and removes the staging file' {
        $dir = [IO.Directory]::CreateDirectory((Join-Path $TestDrive 'existing'))
        $out = Join-Path $dir.FullName 'report.txt'
        [IO.File]::WriteAllText($out, 'old report')
        Write-SystemReport $out
        $text = [IO.File]::ReadAllText($out)
        $text | Should -Match '=== System Information Report ==='
        $text | Should -Not -Match 'old report'
        $dir.GetFiles().Count | Should -Be 1
    }

    It 'preserves the previous report and cleans up when replacement is denied' {
        $dir = [IO.Directory]::CreateDirectory((Join-Path $TestDrive 'locked'))
        $out = Join-Path $dir.FullName 'report.txt'
        [IO.File]::WriteAllText($out, 'original')
        $lock = [IO.File]::Open($out, 'Open', 'Read', 'Read')
        try { { Write-SystemReport $out } | Should -Throw }
        finally { $lock.Dispose() }
        [IO.File]::ReadAllText($out) | Should -BeExactly 'original'
        $dir.GetFiles().Count | Should -Be 1
    }

    It 'does not publish a success report after required inventory fails' {
        Mock Get-CimInstance { throw 'Fixture query denied' }
        $out = Join-Path $TestDrive 'failed.txt'
        { Write-SystemReport $out } | Should -Throw '*Fixture query denied*'
        [IO.File]::Exists($out) | Should -BeFalse
    }
}

Describe 'Generated system report ignore rule' {
    It 'ignores SystemInfo reports and leaves the launcher visible to Git' {
        $git = Get-Command git -ErrorAction Stop
        $ignoreFile = Join-Path $script:Root '.gitignore'
        [IO.File]::Exists($ignoreFile) | Should -BeTrue
        Push-Location $script:Root
        try {
            & $git.Source check-ignore --no-index -q -- 'Misc/SystemInfo_20261224-124502_24524_226.txt'
            $LASTEXITCODE | Should -Be 0
            & $git.Source check-ignore --no-index -q -- 'SystemInfo_report.txt'
            $LASTEXITCODE | Should -Be 0
            & $git.Source check-ignore --no-index -q -- 'Misc/get_system_info.cmd'
            $LASTEXITCODE | Should -Be 1
        }
        finally {
            Pop-Location
        }
    }
}

Describe 'Embedded miscellaneous helper extraction' {
    It 'extracts <Name> byte-for-byte without executing it' -ForEach @(
        @{Name='get_system_info'}, @{Name='WiFiPasswords'}, @{Name='print_queue_viewer'}
    ) {
        $dir = [IO.Directory]::CreateDirectory((Join-Path $TestDrive "$Name & isolated")).FullName
        [void][IO.Directory]::CreateDirectory((Join-Path $dir 'System32'))
        $dest = Join-Path $dir "$Name & fixture.ps1"
        $staged = Join-Path $dir 'launcher.cmd'
        [IO.File]::Copy((Join-Path $script:Misc "$Name.cmd"), $staged)
        Assert-RescueExtractionBranch ([IO.File]::ReadAllText($staged))
        $environment = @{ WINDOWSRESCUE_EXTRACT = $dest; SystemRoot = [Environment]::GetFolderPath('Windows'); TEMP = $dir; PATH = '' }
        $cmd = Join-Path ([Environment]::SystemDirectory) 'cmd.exe'
        Invoke-RescueTestProcess $cmd ('/d /v:off /s /c ""{0}""' -f $staged) $dir $environment | Should -Be 0
        (Get-FileHash -LiteralPath $dest).Hash |
            Should -BeExactly (Get-FileHash -LiteralPath (Join-Path $script:Root "powershell\$Name.ps1")).Hash
    }

    It 'rejects a missing or too-late report extraction gate without launching anything' {
        $text = [IO.File]::ReadAllText((Join-Path $script:Misc 'get_system_info.cmd'))
        $gate = 'if defined WINDOWSRESCUE_EXTRACT goto :extract'
        { Assert-RescueExtractionBranch ($text.Replace($gate, '')) } | Should -Throw
        { Assert-RescueExtractionBranch ($text.Replace($gate, "call :stage_payload`r`n$gate")) } | Should -Throw
    }
}

Describe 'Wi-Fi display gates and synthetic XML' {
    BeforeEach { Mock Wait-WifiDisplayAcknowledgement {} }
    It 'never requests profiles without interactive confirmation' {
        Mock Test-WifiDisplayConsent { $false }
        Mock Get-WifiProfile { throw 'must not be called' }
        Show-WifiProfile | Should -Be 1
        Should -Invoke Get-WifiProfile -Times 0 -Exactly
        Should -Invoke Wait-WifiDisplayAcknowledgement -Times 0 -Exactly
    }

    It 'distinguishes an enumeration failure from an empty list' {
        Mock Test-WifiDisplayConsent { $true }
        Mock Get-WifiProfile { throw 'Fixture denial' }
        Show-WifiProfile | Should -Be 1
        Mock Get-WifiProfile {}
        Show-WifiProfile | Should -Be 0
    }

    It 'refuses a protected, malformed or external entity profile' {
        $xml = '<WLANProfile xmlns="urn:fixture"><MSM><security><sharedKey><protected>true</protected><keyMaterial>fixture-only</keyMaterial></sharedKey></security></MSM></WLANProfile>'
        { Get-WifiKeyFromProfileXml $xml } | Should -Throw '*Protected*'
        { Get-WifiKeyFromProfileXml '<' } | Should -Throw '*Invalid profile XML*'
        { Get-WifiKeyFromProfileXml '<!DOCTYPE test SYSTEM "file:///unread"><test/>' } | Should -Throw '*document type*'
        Get-WifiKeyFromProfileXml ($xml.Replace('true', 'false')) | Should -BeExactly 'fixture-only'
    }

    It 'does not treat an unrelated node as a shared key, or unreadable data as success' {
        Get-WifiKeyFromProfileXml '<WLANProfile><keyMaterial>unrelated</keyMaterial></WLANProfile>' | Should -BeNullOrEmpty
        Mock Test-WifiDisplayConsent { $true }
        Mock Get-WifiProfile { [pscustomobject]@{ Name = 'fixture'; Xml = ''; ReadFailed = $true } }
        Show-WifiProfile | Should -Be 1
    }

    It 'waits once after displaying synthetic keys, without hiding partial failure' {
        Mock Test-WifiDisplayConsent { $true }
        Mock Get-WifiProfile {
            $xml = '<WLANProfile><MSM><security><sharedKey><keyMaterial>fixture-only</keyMaterial></sharedKey></security></MSM></WLANProfile>'
            [pscustomobject]@{ Name = 'fixture A'; Xml = $xml; ReadFailed = $false }
            [pscustomobject]@{ Name = 'fixture B'; Xml = $xml; ReadFailed = $false }
            [pscustomobject]@{ Name = 'unreadable'; Xml = ''; ReadFailed = $true }
        }
        Show-WifiProfile | Should -Be 1
        Should -Invoke Wait-WifiDisplayAcknowledgement -Times 1 -Exactly
    }
}

Describe 'Print queue target and cancellation' {
    BeforeAll {
        function Get-PrintJob { param($PrinterObject) throw "Unexpected queue access $PrinterObject" }
        function Remove-PrintJob { param($InputObject) throw "Unexpected job access $InputObject" }
    }
    BeforeEach {
        $script:QueueError = $false
        $script:Selected = [pscustomobject]@{ Name = 'Office [2]*'; Server = 'Fixture' }
        $script:Jobs = @([pscustomobject]@{ ID = 9; SubmittedTime = 1 }, [pscustomobject]@{ ID = 8; SubmittedTime = 2 })
        $script:Answers = [Collections.Generic.Queue[string]]::new()
        Mock Clear-Host {}
        Mock Wait-ForUserKey {}
        Mock Start-Sleep {}
        Mock Write-Host {}
        Mock Read-Host { $script:Answers.Dequeue() }
        Mock Get-PrintJob { $script:Jobs }
        Mock Remove-PrintJob {
            $script:Jobs = @($script:Jobs | Where-Object { $_.ID -ne $InputObject.ID })
        }
    }

    It 'requires confirmation for either cancellation and ignores out-of-range jobs' {
        foreach ($answer in '999','1','n','A','n','Q') { $script:Answers.Enqueue($answer) }
        Show-PrintQueue $script:Selected | Should -Be 'Quit'
        Should -Invoke Remove-PrintJob -Times 0 -Exactly
        $script:QueueError | Should -BeFalse
    }

    It 'acts only on the confirmed job object from the selected printer object' {
        foreach ($answer in '2','y','Q') { $script:Answers.Enqueue($answer) }
        $cancelledJob = $script:Jobs[1]
        Show-PrintQueue $script:Selected | Should -Be 'Quit'
        Should -Invoke Get-PrintJob -Times 3 -Exactly -ParameterFilter { [object]::ReferenceEquals($PrinterObject,$script:Selected) }
        Should -Invoke Remove-PrintJob -Times 1 -Exactly -ParameterFilter { [object]::ReferenceEquals($InputObject,$cancelledJob) }
        $script:QueueError | Should -BeFalse
    }

    It 'attempts the displayed snapshot and retains partial cancellation failures' {
        foreach ($answer in 'A','y','Q') { $script:Answers.Enqueue($answer) }
        $script:QueueReads = 0
        $script:LaterJob = [pscustomobject]@{ ID = 9; SubmittedTime = 3 }
        Mock Get-PrintJob {
            $script:QueueReads++
            if ($script:QueueReads -eq 1) { return $script:Jobs }
            return $script:LaterJob
        }
        Mock Remove-PrintJob { if ($InputObject.ID -eq 9) { throw 'Fixture denial' } }
        Show-PrintQueue $script:Selected | Should -Be 'Quit'
        Should -Invoke Remove-PrintJob -Times 2 -Exactly
        Should -Invoke Remove-PrintJob -Times 1 -Exactly -ParameterFilter { [object]::ReferenceEquals($InputObject,$script:Jobs[0]) }
        Should -Invoke Remove-PrintJob -Times 1 -Exactly -ParameterFilter { [object]::ReferenceEquals($InputObject,$script:Jobs[1]) }
        Should -Invoke Remove-PrintJob -Times 0 -Exactly -ParameterFilter { [object]::ReferenceEquals($InputObject,$script:LaterJob) }
        $script:QueueError | Should -BeTrue
    }

    It 'does not report success when a cancelled job is still queued' {
        foreach ($answer in '1','y','Q') { $script:Answers.Enqueue($answer) }
        $script:HostLines = New-Object System.Collections.Generic.List[string]
        Mock Write-Host { if ($null -ne $Object) { $script:HostLines.Add([string]$Object) } }
        Mock Remove-PrintJob {}
        Show-PrintQueue $script:Selected | Should -Be 'Quit'
        Should -Invoke Remove-PrintJob -Times 1 -Exactly
        $script:QueueError | Should -BeTrue
        ($script:HostLines -join "`n") | Should -Not -Match 'Job cancelled successfully'
        ($script:HostLines -join "`n") | Should -Match 'still in the queue'
    }

    It 'does not report a full clear when cancelled jobs remain queued' {
        foreach ($answer in 'A','Y','Q') { $script:Answers.Enqueue($answer) }
        $script:HostLines = New-Object System.Collections.Generic.List[string]
        Mock Write-Host { if ($null -ne $Object) { $script:HostLines.Add([string]$Object) } }
        Mock Remove-PrintJob {}
        Show-PrintQueue $script:Selected | Should -Be 'Quit'
        Should -Invoke Remove-PrintJob -Times 2 -Exactly
        $script:QueueError | Should -BeTrue
        ($script:HostLines -join "`n") | Should -Not -Match 'job\(s\) cancelled successfully'
        ($script:HostLines -join "`n") | Should -Match 'still in the queue'
    }
}

Describe 'Print queue printer enumeration failures' {
    BeforeAll {
        function Get-Printer { throw 'Unexpected printer enumeration' }
    }
    BeforeEach {
        $script:QueueError = $false
        Mock Clear-Host {}
        Mock Wait-ForUserKey {}
        Mock Write-Host {}
        Mock Get-Printer { throw 'The spooler service is not reachable.' }
    }

    It 'returns without throwing when printers cannot be listed' {
        { Show-PrinterMenu } | Should -Not -Throw
        Show-PrinterMenu | Should -BeNullOrEmpty
        $script:QueueError | Should -BeTrue
    }
}

Describe 'Speech payload with fake synthesizer' {
    BeforeAll {
        $script:Speech = [IO.File]::ReadAllText((Join-Path $script:Root 'ps\Invoke-SpeechMessage.ps1')).TrimEnd()
        $script:Wrapper = [IO.File]::ReadAllText((Join-Path $script:Misc 'tts.cmd'))
        $script:Inline = [regex]::Match($script:Wrapper,'(?m)-Command "([^\r\n]+)"').Groups[1].Value
        if (-not ('MiscSpeechFixture' -as [type])) {
            Add-Type 'public class MiscSpeechFixture : System.IDisposable { public static string Text; public static bool Disposed; public void Speak(string message) { Text = message; if(message == "fail") throw new System.Exception("fixture failure"); } public void Dispose() { Disposed = true; } }'
        }
        $script:FakeSpeech = [scriptblock]::Create($script:Speech.Replace('Add-Type -AssemblyName System.Speech; ', '').Replace('System.Speech.Synthesis.SpeechSynthesizer','MiscSpeechFixture'))
    }
    BeforeEach {
        $script:Previous = $env:TTS_MESSAGE
        [MiscSpeechFixture]::Text = $null
        [MiscSpeechFixture]::Disposed = $false
    }
    AfterEach { $env:TTS_MESSAGE = $script:Previous }
    It 'uses the same payload and speaks the environment value literally' {
        $script:Inline | Should -BeExactly $script:Speech
        $env:TTS_MESSAGE = 'fixture & (test) "ok" ! % |'
        function Read-Host { throw 'Read-Host should not run when the message is already set.' }
        & $script:FakeSpeech
        [MiscSpeechFixture]::Text | Should -BeExactly $env:TTS_MESSAGE
        [MiscSpeechFixture]::Disposed | Should -BeTrue
    }
    It 'strips one wrapping quote pair copied from command-line arguments' {
        $quote = [string][char]34
        $env:TTS_MESSAGE = $quote + 'Hello there, I am a machine.' + $quote
        function Read-Host { throw 'Read-Host should not run when the message is already set.' }
        & $script:FakeSpeech
        [MiscSpeechFixture]::Text | Should -BeExactly 'Hello there, I am a machine.'
        [MiscSpeechFixture]::Disposed | Should -BeTrue
    }
    It 'prompts when the internal transport is empty and speaks the typed text' {
        $env:TTS_MESSAGE = ''
        function Read-Host {
            param($Prompt)
            $Prompt | Should -BeExactly 'Text to speak'
            return 'typed from prompt'
        }
        & $script:FakeSpeech
        [MiscSpeechFixture]::Text | Should -BeExactly 'typed from prompt'
        [MiscSpeechFixture]::Disposed | Should -BeTrue
    }
    It 'propagates failure and disposes the synthesizer' {
        $env:TTS_MESSAGE = 'fail'
        { & $script:FakeSpeech } | Should -Throw '*fixture failure*'
        [MiscSpeechFixture]::Disposed | Should -BeTrue
    }
    It 'rejects empty or blank input before accessing audio' {
        $env:TTS_MESSAGE = '  '
        function Read-Host { return '  ' }
        { & $script:FakeSpeech } | Should -Throw '*text to speak*'
        [MiscSpeechFixture]::Disposed | Should -BeFalse
        [MiscSpeechFixture]::Text | Should -BeNullOrEmpty
    }
    It 'copies arguments into the internal transport without putting them on the PowerShell command line' {
        $script:Wrapper | Should -Match 'set "TTS_MESSAGE="'
        $script:Wrapper | Should -Match 'set "TTS_MESSAGE=%\*"'
        $script:Wrapper | Should -Not -Match 'if not defined TTS_MESSAGE'
        $script:Wrapper | Should -Not -Match '-NonInteractive'
        $script:Wrapper | Should -Match '(?m)-Command "[^"\r\n]+"\r?$'
        $script:Wrapper | Should -Not -Match '(?m)-Command "[^"\r\n]+"[ \t]+\S'
    }
}
