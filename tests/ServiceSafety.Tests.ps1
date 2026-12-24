# Only cmd.exe runs for real. Every native utility, service, store, policy,
# registry read, file mutation and connectivity probe in the repair bodies is stubbed.
BeforeAll {
    $script:root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
    . (Join-Path $PSScriptRoot 'RepairTestHelpers.ps1')
    # Check before any dot-source, including helper-only tests outside Invoke-ServiceBody.
    $certPath = Join-Path $root 'powershell\repair_certificates.ps1'
    $parseErrors = $null
    $ast = [Management.Automation.Language.Parser]::ParseFile($certPath, [ref]$null, [ref]$parseErrors)
    if ($parseErrors -or $ast.ParamBlock -or $ast.BeginBlock -or $ast.ProcessBlock -or $ast.DynamicParamBlock) { throw 'Unexpected certificate script entry point.' }
    $entryCode = @($ast.EndBlock.Statements | Where-Object { $_ -isnot [Management.Automation.Language.FunctionDefinitionAst] } |
            ForEach-Object { $_.Extent.Text })
    if (($entryCode -join "`n") -cne "`$ErrorActionPreference = 'Stop'`nif (`$MyInvocation.InvocationName -ne '.') { exit (Invoke-CertificateRepair) }") {
        throw 'Certificate script has unreviewed top-level code; refusing to dot-source.'
    }
    $script:fake = (New-Item -ItemType Directory -Path (Join-Path $TestDrive 'fake Windows')).FullName
    $null = New-Item -Type Directory -Path "$fake\System32", "$fake\Logs"
    Copy-Item -LiteralPath (Join-Path ([Environment]::SystemDirectory) 'findstr.exe') -Destination (Join-Path "$fake\System32" 'findstr.exe')
    $psSource = Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell'
    $null = New-Item -ItemType Junction -Path (Join-Path "$fake\System32" 'WindowsPowerShell') -Target $psSource
    $script:runner = Join-Path $fake 'fixture.cmd'
    [IO.File]::WriteAllLines($runner, @('@echo off', '>>"%TRACE%" echo %*', 'if /i "%1"=="choice" exit /b %VOTE%',
            'if /i "%1"=="ipconfig" exit /b %NATIVE_RC%',
            'if /i "%1"=="netsh" goto :netsh',
            'if /i "%1"=="powershell" goto :powershell', 'exit /b 0',
            ':powershell',
            'echo %* | findstr /C:"-File" >nul && exit /b %NATIVE_RC%',
            'if defined WR_PS1 if not exist "%WR_PS1%" type nul > "%WR_PS1%"',
            'exit /b 0',
            ':netsh',
            'if /i "%NETSH_MODE%"=="restart" echo Restart the computer to complete this action.',
            'if /i "%NETSH_MODE%"=="denied" echo Access is denied.',
            'exit /b %NATIVE_RC%'))

    function Invoke-ServiceBatch {
        param([string]$Name, [string]$Vote = '1', [int]$Code = 0, [string]$Options = '', [string]$NetshMode = '', [switch]$Extract)
        $text = [IO.File]::ReadAllText((Join-Path $root "$Name.cmd"))
        if ($Extract) {
            # Validate the reachable path, then run the original extractor unmodified.
            Assert-RescueExtractionBranch $text
        }
        else {
            $split = $text -split '(?m)^:WR_PAYLOAD\r?$', 2
            $split[0] = $split[0] -replace '(?im)^(\s*)"%SystemRoot%\\System32\\(?:WindowsPowerShell\\v1\.0\\)?(?!findstr\.exe)([a-z0-9]+)\.exe"', '$1call "%FIXTURE%" $2'
            $split[0] = $split[0] -replace '(?im)^(\s*)"%PSEXE%"', '$1call "%FIXTURE%" powershell'
            $text = $split -join ':WR_PAYLOAD'
            if ($text -match '(?im)^(?!echo\()(?:\s*(?:netsh|ipconfig|fltmc|powershell|net|choice)(?:\.exe)?\s)') {
                throw 'Unstubbed system command in fixture.'
            }
        }
        $cmd = Join-Path $fake 'probe.cmd'
        [IO.File]::WriteAllText($cmd, $text, [Text.Encoding]::ASCII)
        $trace = Join-Path $fake ('trace_' + [guid]::NewGuid())
        $dest = "$trace.ps1"
        $p = New-Object Diagnostics.Process
        try {
            $p.StartInfo.FileName = $env:ComSpec
            $p.StartInfo.WorkingDirectory = $fake
            $p.StartInfo.Arguments = "/d /c probe.cmd $Options"
            $p.StartInfo.UseShellExecute = $false
            $p.StartInfo.RedirectStandardOutput = $true
            $p.StartInfo.RedirectStandardError = $true
            $e = $p.StartInfo.EnvironmentVariables
            $e['SystemRoot'] = $(if ($Extract) { [Environment]::GetFolderPath('Windows') } else { $fake })
            $e['TEMP'] = $fake
            $e['LOCALAPPDATA'] = $fake
            $e['PATH'] = "$fake\System32"
            $e['FIXTURE'] = $runner
            $e['TRACE'] = $trace
            $e['VOTE'] = $Vote
            $e['NATIVE_RC'] = [string]$Code
            $e['NETSH_MODE'] = $NetshMode
            $e['ERRORLEVEL'] = '99'
            $e.Remove('WINDOWSRESCUE_EXTRACT')
            if ($Extract) { $e['WINDOWSRESCUE_EXTRACT'] = $dest }
            [void]$p.Start()
            $stdout = $p.StandardOutput.ReadToEndAsync()
            $stderr = $p.StandardError.ReadToEndAsync()
            if (-not $p.WaitForExit(15000)) { $p.Kill(); throw "Timed out: $Name" }
            $calls = if ([IO.File]::Exists($trace)) { [IO.File]::ReadAllText($trace) } else { '' }
            return @{ Code = $p.ExitCode; Calls = $calls; File = $dest; Output = $stdout.Result + $stderr.Result }
        }
        finally { $p.Dispose() }
    }

    function Invoke-ServiceBody {
        param([string]$Name, [hashtable]$State)
        if ($null -eq $State.Trace) { throw 'Fixture requires an event trace.' }
        $handlers = @{ repair_network_issues = 'Invoke-NetworkRepair'; repair_certificates = 'Invoke-CertificateRepair'
            repair_security_issues = 'Invoke-SecurityRepair'; repair_user_account_issues = 'Invoke-AccountRepair' }
        $entry = $handlers[$Name]
        . (Join-Path $root "powershell\$Name.ps1")
        function Start-RescueLog {}
        function Write-RescueLog { param($Level, $Message) $State.Trace.Add("$Level $Message") }
        function Get-Service {
            param($Name)
            if ($State.ProviderError) { throw 'Fixture service provider unavailable' }
            [pscustomobject]@{ Status = $State.Status; StartType = $State.StartType; Name = $Name }
        }
        function Start-Service { param($Name) $State.Trace.Add("start $Name"); if (-not $State.Stuck) { $State.Status = 'Running' } }
        function Invoke-Native {
            param($FilePath, $ArgumentList)
            $State.Trace.Add("native $FilePath $($ArgumentList -join '|')")
            if ($ArgumentList -contains 'Broken') { throw 'Fixture adapter disappeared' }
            [pscustomobject]@{ ExitCode = [int]$State.NativeCode; Output = 'fixture diagnostic' }
        }
        function Test-RescueConnectivity { if ($State.ProviderError) { throw 'Unavailable' }; return $State.Connected }
        function Get-NetIPInterface {
            param($InterfaceIndex)
            if ($State.ProviderError) { throw 'Unavailable' }
            if (-not $InterfaceIndex) { return $State.Interfaces }
            $interfaces = if ($State.ContainsKey('LiveInterfaces')) { $State.LiveInterfaces } else { $State.Interfaces }
            $interfaces | Where-Object { $_.InterfaceIndex -eq $InterfaceIndex }
        }
        function Get-NetFirewallProfile {
            param($PolicyStore)
            if ($PolicyStore -ne 'ActiveStore') { throw 'Wrong firewall store.' }
            if ($State.ProviderError) { return }
            [pscustomobject]@{ Name = 'Public'; Enabled = $State.Firewall }
        }
        function Set-NetFirewallProfile { param($Name) $State.Trace.Add("firewall $Name"); if ($State.Applies) { $State.Firewall = 'True' } }
        function Get-ItemProperty { if ($State.ProviderError) { throw 'Unavailable' }; $State.Settings }
        function Get-CimInstance { if ($State.ProviderError) { throw 'Unavailable' }; $State.Profiles }
        function Get-LocalUser {
            param($SID)
            if ($State.ProviderError) { throw 'Unavailable' }
            if (-not $SID) { $State.Users } else { $State.GuestAfter }
        }
        function Disable-LocalUser { param($SID) $State.Trace.Add("disable $($SID.Value)") }
        function Get-MpComputerStatus { [pscustomobject]@{ RealTimeProtectionEnabled = $State.RealTime; AMRunningMode = $State.Mode } }
        function Set-MpPreference { $State.Trace.Add('defender'); $State.RealTime = $State.Applies }
        function Get-BitLockerVolume { if ($State.ProviderError) { throw 'Unavailable' }; $State.Volumes }
        function Start-Process {
            param($FilePath, $ArgumentList)
            $State.Trace.Add("$FilePath $ArgumentList")
            if ($State.ProviderError) { throw 'Unavailable' }
            [pscustomobject]@{ ExitCode = [int](-not $State.Policy) }
        }
        function Get-ChildItem { if ($State.StoreError) { throw 'Access denied' }; $State.Certs }
        function Invoke-Certutil {
            param($Arguments)
            $State.Trace.Add("certutil $($Arguments -join '|')")
            if ($State.FreshFailed -and $Arguments -contains '-f') { throw 'Download unavailable' }
            if ($State.KeyError -and $Arguments -contains '-repairstore') {
                $err = [InvalidOperationException]::new('Fixture key lookup')
                $err.Data['CertutilExitCode'] = $State.KeyError
                throw $err
            }
            if ($State.AlgUnsupported -and $Arguments -contains '-verifyCTL') {
                $err = [InvalidOperationException]::new('Invalid algorithm specified.')
                $err.Data['CertutilExitCode'] = -2146893816
                throw $err
            }
            if ($State.CertError -and $Arguments -contains $State.CertError) { throw 'Fixture certutil failure' }
        }
        function Update-EffectiveTrustList { param($List) if ($State.Stale -eq $List) { throw "Stale $List" } }
        function Test-Path {
            param($LiteralPath)
            return (($State.ScratchPresent -and $LiteralPath -like '*windowsrescue_certs_*') -or ($State.Policy -and $LiteralPath -like '*windowsrescue_secpol_*'))
        }
        function New-Item {}
        function Remove-Item {
            param($LiteralPath)
            if ($State.CleanupDenied) { throw 'Fixture delete denied' }
            if ($State.ScratchPresent -and $LiteralPath -like '*windowsrescue_certs_*') { $State.Trace.Add('cleanup') }
            elseif ($State.Policy -and $LiteralPath -like '*windowsrescue_secpol_*') { $State.Trace.Add('policy cleanup') }
            else { throw 'Unexpected removal' }
        }
        function Get-Content { if ($State.Policy) { return $State.Policy }; throw 'Unexpected read' }
        # Fail closed if production acquires a new side effect.
        $pure = @('Join-Path', 'Get-Date', 'Out-Null', 'Where-Object', 'Select-Object', 'ForEach-Object')
        $bodyAst = (Get-Command $entry -CommandType Function).ScriptBlock.Ast
        foreach ($command in $bodyAst.FindAll({ param($n) $n -is [Management.Automation.Language.CommandAst] }, $true)) {
            $key = $command.GetCommandName()
            $fixtures = @('Start-RescueLog', 'Write-RescueLog', 'Get-Service', 'Start-Service', 'Invoke-Native', 'Test-RescueConnectivity',
                'Get-NetIPInterface', 'Get-NetFirewallProfile', 'Set-NetFirewallProfile', 'Get-ItemProperty',
                'Get-CimInstance', 'Get-LocalUser', 'Disable-LocalUser', 'Get-MpComputerStatus', 'Set-MpPreference',
                'Get-BitLockerVolume', 'Start-Process', 'Get-ChildItem', 'Invoke-Certutil', 'Update-EffectiveTrustList', 'Test-Path', 'New-Item', 'Remove-Item', 'Get-Content')
            if (-not $key -or ($key -notin $pure -and $key -notin $fixtures)) {
                throw "No fixture for $key"
            }
        }
        & $entry
    }
}

Describe 'Standalone repair dispatch' {
    It 'extracts a byte-identical <_> without launching any utility' -ForEach @(
        'repair_network_issues', 'repair_path', 'repair_certificates', 'repair_security_issues', 'repair_user_account_issues'
    ) {
        $r = Invoke-ServiceBatch $_ -Extract
        $r.Code | Should -Be 0 -Because $r.Output
        $r.Calls | Should -BeNullOrEmpty
        [Convert]::ToBase64String([IO.File]::ReadAllBytes($r.File)) | Should -BeExactly (
            [Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $root "powershell\$_.ps1"))))
    }
    It 'maps /y to -Yes and propagates the payload status' {
        $r = Invoke-ServiceBatch repair_path -Options '/y' -Code 7
        $r.Code | Should -Be 7 -Because $r.Output
        $r.Calls | Should -Match 'run\.ps1" -Yes'
        (Invoke-ServiceBatch repair_path -Options '/bad').Code | Should -Be 2
        foreach ($argsText in '/y "" extra', '-Yes ""', '/y extra') {
            $rejected = Invoke-ServiceBatch repair_path -Options $argsText
            $rejected.Code | Should -Be 2
            $rejected.Calls | Should -BeNullOrEmpty
        }
    }
    It 'only resets <_> on an exact affirmative result' -ForEach @('reset_firewall', 'reset_tcpip', 'reset_winsock') {
        foreach ($vote in 0, 2, 255) {
            $r = Invoke-ServiceBatch $_ -Vote $vote
            $r.Calls | Should -Not -Match 'netsh'
            $r.Code | Should -Be ([int]($vote -ne 2))
        }
        $r = Invoke-ServiceBatch $_ -Code 23
        if ($_ -eq 'reset_tcpip') {
            $r.Code | Should -Be 1
            $r.Calls | Should -Match 'powershell'
        }
        else {
            $r.Code | Should -Be 23
        }
        $r.Calls | Should -Match 'netsh .*reset'
        $r.Calls | Should -Not -Match 'allprofiles state on'
        $ok = Invoke-ServiceBatch $_
        $ok.Code | Should -Be 0
        if ($_ -eq 'reset_tcpip') { $ok.Calls | Should -Not -Match 'powershell' }
    }
    It 'treats a completed TCP/IP reset as success when netsh returns 1' {
        $r = Invoke-ServiceBatch reset_tcpip -Code 1 -NetshMode restart
        $r.Code | Should -Be 0 -Because $r.Output
        $r.Calls | Should -Match 'netsh .*reset'
        $r.Calls | Should -Not -Match 'powershell'
        $r.Output | Should -Match 'Restart the computer to complete this action.'
    }
    It 'repairs NSI permissions when TCP/IP reset is denied' {
        $r = Invoke-ServiceBatch reset_tcpip -Code 1 -NetshMode denied
        $r.Code | Should -Be 1 -Because $r.Output
        $r.Calls | Should -Match 'powershell'
        $r.Output | Should -Match 'Access is denied'
    }
    It 'repairs NSI reset keys without granting Everyone' {
        $text = [IO.File]::ReadAllText((Join-Path $root 'powershell\reset_tcpip.ps1'))
        $text | Should -Match 'BUILTIN\\Administrators'
        $text | Should -Match 'NT AUTHORITY\\SYSTEM'
        $text | Should -Not -Match 'Everyone'
        $text | Should -Match 'FullControl'
        $text | Should -Match 'OpenSubKey'
        $text | Should -Match 'GetAccessControl'
        $text | Should -Match 'SetAccessControl'
        $text | Should -Not -Match 'Get-Acl'
        $text | Should -Not -Match 'Set-Acl'
    }
    It 'returns ipconfig status from the DNS-only wrapper' {
        $r = Invoke-ServiceBatch flush_dns -Code 19
        $r.Calls | Should -Match 'ipconfig /flushdns'
        $r.Code | Should -Be 19
    }
}

Describe 'Service and certificate repair decisions' {
    BeforeEach {
        $script:state = @{ Trace = (New-Object 'Collections.Generic.List[string]'); Status = 'Running'; StartType = 'Manual'; Firewall = 'True'; RealTime = $false; AlgUnsupported = $false }
    }
    It 'starts DNS before flushing, rejecting ambiguous adapter selectors and skipping static or disconnected adapters' {
        $state.Status = 'Stopped'
        $state.Interfaces = @(
            @{ Dhcp = 'Enabled'; ConnectionState = 'Connected'; InterfaceAlias = '*ether*' }
            @{ Dhcp = 'Enabled'; ConnectionState = 'Connected'; InterfaceAlias = '' }
            @{ Dhcp = 'Enabled'; ConnectionState = 'Connected'; InterfaceAlias = 'Local Network' }
            @{ Dhcp = 'Disabled'; ConnectionState = 'Connected'; InterfaceAlias = 'Static' }
            @{ Dhcp = 'Enabled'; ConnectionState = 'Disconnected'; InterfaceAlias = 'Offline' }
        )
        for ($i = 0; $i -lt $state.Interfaces.Count; $i++) { $state.Interfaces[$i].InterfaceIndex = $i + 1 }
        (Invoke-ServiceBody repair_network_issues $state) | Should -Be 1
        $calls = $state.Trace -join "`n"
        $calls | Should -Match '(?s)start Dnscache.*native [^\n]*/flushdns'
        @($state.Trace | Where-Object { $_ -match '^native .*/renew' }) | Should -HaveCount 1
        $calls | Should -Match '/renew\|Local Network'
    }
    It 'does not start a paused or disabled profile service' {
        foreach ($status in 'Paused', 'StartPending', 'Stopped') {
            $state.Status = $status
            $state.StartType = if ($status -eq 'Stopped') { 'Disabled' } else { 'Manual' }
            (Invoke-ServiceBody repair_user_account_issues $state) | Should -Be 0
        }
        $state.Trace | Should -Not -Contain 'start ProfSvc'
        $state.Status = 'Stopped'
        $state.StartType = 'Manual'
        (Invoke-ServiceBody repair_user_account_issues $state) | Should -Be 0
        $state.Trace | Should -Contain 'start ProfSvc'
    }
    It 'does not start disabled DNS or ignore a failed cache flush' {
        $state.Status = 'Stopped'
        $state.StartType = 'Disabled'
        $state.NativeCode = 5
        (Invoke-ServiceBody repair_network_issues $state) | Should -Be 1
        $state.Trace | Should -Not -Contain 'start Dnscache'
        ($state.Trace -join ' ') | Should -Match 'fixture diagnostic'
    }
    It 'continues other renewals after a disconnected adapter throws and leaves proxy and firewall intact' {
        $state.Interfaces = @('Broken', 'Working') | ForEach-Object { @{ Dhcp = 'Enabled'; ConnectionState = 'Connected'; InterfaceAlias = $_ } }
        $state.Interfaces[0].InterfaceIndex = 5
        $state.Interfaces[1].InterfaceIndex = 7
        $state.Settings = @{ ProxyEnable = 1 }
        $state.Connected = $true
        $state.Firewall = 'False'
        (Invoke-ServiceBody repair_network_issues $state) | Should -Be 1
        ($state.Trace -join ' ') | Should -Match 'Fixture adapter disappeared.*Renewed the DHCP lease on Working'
        ($state.Trace -join ' ') | Should -Match 'Firewall profile off.*proxy is enabled.*answered the test packet'
    }
    It 'skips disconnected, static and vanished adapters and uses the current alias' {
        $state.Interfaces = @(1..4 | ForEach-Object { @{ InterfaceIndex = $_; Dhcp = 'Enabled'; ConnectionState = 'Connected'; InterfaceAlias = "old$_" } })
        $state.LiveInterfaces = @(@{ InterfaceIndex = 1; Dhcp = 'Enabled'; ConnectionState = 'Disconnected' },
            @{ InterfaceIndex = 2; Dhcp = 'Disabled'; ConnectionState = 'Connected' },
            @{ InterfaceIndex = 4; Dhcp = 'Enabled'; ConnectionState = 'Connected'; InterfaceAlias = 'renamed' })
        (Invoke-ServiceBody repair_network_issues $state) | Should -Be 0
        $calls = @($state.Trace | Where-Object { $_ -match '^native .*/renew' })
        $calls | Should -HaveCount 1
        $calls[0] | Should -Match '/renew\|renamed$'
    }
    It 'recognizes Defender Passive without attempting an active-mode write' {
        $state.Mode = 'Passive'
        (Invoke-ServiceBody repair_security_issues $state) | Should -Be 0
        $state.Trace | Should -Not -Contain 'defender'
    }
    It 'does not claim to start DNS or profile services that remain stopped' -ForEach @('repair_user_account_issues', 'repair_network_issues') {
        $state.Status = 'Stopped'
        $state.Stuck = $true
        (Invoke-ServiceBody $_ $state) | Should -Be 1
        ($state.Trace -join ' ') | Should -Match 'did not reach Running'
    }
    It 'returns failure on inaccessible required providers for <_>' -ForEach @('repair_user_account_issues', 'repair_network_issues', 'repair_security_issues') {
        $state.ProviderError = $true
        (Invoke-ServiceBody $_ $state) | Should -Be 1
        ($state.Trace -join ' ') | Should -Match 'ERROR'
        $state.Trace | Should -Not -Contain 'defender'
    }
    It 'reports a missing profile path without claiming every folder exists' {
        $state.Profiles = @(@{ LocalPath = ''; SID = 'fixture' })
        (Invoke-ServiceBody repair_user_account_issues $state) | Should -Be 0
        ($state.Trace -join ' ') | Should -Match 'no folder path'
        ($state.Trace -join ' ') | Should -Not -Match 'Every registered profile folder is present'
    }
    It 'does not report success when effective firewall policy blocks a repair' {
        $state.Firewall = 'False'
        $state.Mode = 'Passive Mode'
        (Invoke-ServiceBody repair_security_issues $state) | Should -Be 1
        $state.Trace | Should -Contain 'firewall Public'
        $state.Trace | Should -Not -Contain 'defender'
    }
    It 'returns failure when active Defender remains disabled after the change' {
        $state.Mode = 'Normal'
        (Invoke-ServiceBody repair_security_issues $state) | Should -Be 1
        $state.Trace | Should -Contain 'defender'
    }
    It 'targets the Guest RID rather than an account name and requires readback' {
        $state.Mode = 'Passive Mode'
        $state.Users = @(@{ SID = @{ Value = 'S-1-5-21-1-501' }; Name = 'Renamed'; Enabled = $true },
            @{ SID = @{ Value = 'S-1-5-21-1-1001' }; Name = 'Guest'; Enabled = $true })
        (Invoke-ServiceBody repair_security_issues $state) | Should -Be 1
        $state.Trace | Should -Contain 'disable S-1-5-21-1-501'
        $state.Trace | Should -Not -Contain 'disable S-1-5-21-1-1001'
        $state.GuestAfter = @{ Enabled = $false }
        (Invoke-ServiceBody repair_security_issues $state) | Should -Be 0
    }
    It 'verifies effective firewall and Defender state after successful repairs' {
        $state.Firewall = 'False'
        $state.Mode = 'Normal'
        $state.Applies = $true
        (Invoke-ServiceBody repair_security_issues $state) | Should -Be 0
        (Invoke-ServiceBody repair_security_issues $state) | Should -Be 0
        @($state.Trace | Where-Object { $_ -eq 'defender' }) | Should -HaveCount 1
        @($state.Trace | Where-Object { $_ -eq 'firewall Public' }) | Should -HaveCount 1
    }
    It 'reports BitLocker, shares and password policy without changing them or an already disabled Guest' {
        $state.Status = 'Stopped'
        $state.Settings = @{ fDenyTSConnections = 1; AutoShareWks = 0; AutoShareServer = 0 }
        $state.Volumes = @(@{ VolumeType = 'OperatingSystem'; MountPoint = 'C:'; ProtectionStatus = 'On' })
        $state.Users = @(@{ Enabled = $false; Name = 'Visitor'; SID = @{ Value = 'S-1-5-21-1-501' } })
        foreach ($policy in 'MinimumPasswordLength = 12', 'OtherPolicy = 0') {
            $state.Policy = $policy
            (Invoke-ServiceBody repair_security_issues $state) | Should -Be 0
        }
        $trace = $state.Trace -join "`n"
        $trace | Should -Match 'Minimum password length is 12'
        $trace | Should -Match 'was not present'
        $trace | Should -Match 'already disabled: Visitor'
        $trace | Should -Match 'BitLocker on C:'
        $trace | Should -Not -Match '(?m)^disable |^defender$'
        $trace | Should -Match '/cfg "[^"]+\.cfg" /quiet'
        $state.Trace | Should -Contain 'policy cleanup'
        $state.CleanupDenied = $true
        (Invoke-ServiceBody repair_security_issues $state) | Should -Be 1
        ($state.Trace -join ' ') | Should -Match 'Could not remove security policy export'
    }
    It 'attempts relinking only missing associations and never purges offline caches' {
        $state.Certs = @(@{ HasPrivateKey = $true; Thumbprint = 'linked' }, @{ HasPrivateKey = $false; Thumbprint = 'orphan' })
        (Invoke-ServiceBody repair_certificates $state) | Should -Be 0
        @($state.Trace | Where-Object { $_ -match '-repairstore' }) | Should -Be @('certutil -silent|-repairstore|My|orphan')
        ($state.Trace -join ' ') | Should -Not -Match '-urlcache|-PolicyCache'
        $state.StoreError = $true
        (Invoke-ServiceBody repair_certificates $state) | Should -Be 1
    }
    It 'retains a failed certutil result while continuing independent operations and cleaning scratch' -ForEach @(
        '-syncWithWU', '-generateSSTFromWU', '-verifyCTL', '-repairstore'
    ) {
        $state.Certs = @(@{ HasPrivateKey = $false; Thumbprint = 'first' })
        $state.ScratchPresent = $true
        $state.CertError = $_
        (Invoke-ServiceBody repair_certificates $state) | Should -Be 1
        $state.Trace | Should -Contain 'certutil -f|-verifyCTL|DisallowedWU'
        $state.Trace | Should -Contain 'cleanup'
    }
    It 'reports a leftover certificate scratch directory as failure' {
        $state.ScratchPresent = $true
        $state.CleanupDenied = $true
        (Invoke-ServiceBody repair_certificates $state) | Should -Be 1
        ($state.Trace -join ' ') | Should -Match 'Could not remove scratch folder'
    }
    It 'warns and continues when CTL verification reports an unsupported algorithm' {
        $state.AlgUnsupported = $true
        (Invoke-ServiceBody repair_certificates $state) | Should -Be 0
        ($state.Trace -join ' ') | Should -Match 'unsupported algorithm'
        ($state.Trace -join ' ') | Should -Match 'Certificate repair finished'
    }
    It 'separates cached CTL validity, fresh download status and effective cache currency' {
        $state.FreshFailed = $true
        (Invoke-ServiceBody repair_certificates $state) | Should -Be 1
        foreach ($list in 'AuthRootWU', 'DisallowedWU') {
            $state.Trace | Should -Contain "certutil -verifyCTL|$list"
            ($state.Trace -join ' ') | Should -Match "Cached $list verified"
        }
        $state.FreshFailed = $false
        $state.Stale = 'DisallowedWU'
        (Invoke-ServiceBody repair_certificates $state) | Should -Be 1
        $state.Trace | Should -Contain 'ERROR Stale DisallowedWU'
    }
    It 'skips only no-matching-key during relinking' {
        $state.Certs = @(@{ HasPrivateKey = $false; Thumbprint = 'publicOnly' })
        $state.KeyError = -2146893807
        (Invoke-ServiceBody repair_certificates $state) | Should -Be 0
        $state.KeyError = -2147024891
        (Invoke-ServiceBody repair_certificates $state) | Should -Be 1
    }
}

Describe 'Lossless PATH cleanup' {
    BeforeAll { . (Join-Path $root 'powershell\repair_path.ps1') }
    It 'preserves quoted semicolons, variable roots, and drive roots across repeated runs' {
        function Test-Path { $false }
        $clean = Repair-PathValue '"C:\A;B";"c:\a;b";%SystemDrive%\;C:\;;C:\tool\'
        $clean.Value | Should -BeExactly '"C:\A;B";%SystemDrive%\;C:\;C:\tool'
        (Repair-PathValue $clean.Value).Changed | Should -BeFalse
    }
    It 'rejects malformed entries rather than rewriting the search order' {
        function Test-Path { $false }
        { Repair-PathValue 'C:\keep;"C:\broken;C:\tail' } | Should -Throw '*quotes*'
    }
    It 'rejects a value that changed after backup without writing registry state' {
        function Get-PathState { @{ Present = $true; Value = 'C:\new;C:\new'; Kind = 'String' } }
        function Set-PathState { throw 'Unexpected registry write' }
        $expected = @{ Present = $true; Value = 'C:\old;C:\old'; Kind = 'String' }
        { Repair-OnePath User ([Microsoft.Win32.Registry]::CurrentUser) Environment -ExpectedState $expected } |
            Should -Throw '*changed since backup*'
    }
    It 'backs up raw scopes before writing and notifies after a partial or complete change' {
        $fixture = @{ FailMachine = $true; InvalidMachine = $false; Events = (New-Object 'Collections.Generic.List[string]') }
        function Test-Path { $true }
        function New-Item { throw 'Unexpected directory creation' }
        function Test-PathAdministrator { $true }
        function Write-RescueLog { param($Level, $Message) if ($Level -eq 'ERROR') { $fixture.Message = $Message } }
        function Backup-PathState { param($Path, $Lines) $fixture.Events.Add("backup $Path $($Lines -join '|')") }
        function Send-SettingChange { $fixture.Events.Add('notify'); if ($fixture.NotifyDenied) { throw 'Notification timeout' } }
        function Get-PathState {
            param($Root, $SubKey)
            $null = $Root
            $raw = if ($SubKey -eq 'Environment') { '%root%;%root%' } elseif ($fixture.InvalidMachine) { ';;' } else { 'D:\a;D:\a' }
            @{ Value = $raw; Kind = [Microsoft.Win32.RegistryValueKind]::ExpandString; Present = $true }
        }
        function Set-PathState {
            param($Root, $SubKey, $Value, $Kind, $CommitState)
            $null = $Root
            $fixture.Events.Add("write $Value $Kind")
            if ($SubKey -ne 'Environment' -and $fixture.FailMachine) { throw 'Fixture write denied' }
            $CommitState.Written = $true
            if ($fixture.ReadbackError) { throw 'Verification failed after commit' }
        }
        foreach ($fail in $true, $false) {
            $fixture.Events.Clear()
            $fixture.FailMachine = $fail
            (Invoke-PathRepair -Yes) | Should -Be ([int]$fail)
            $fixture.Events[0] | Should -Match 'USER\|ExpandString\|%root%;%root%\|MACHINE\|ExpandString\|D:'
            $fixture.Events[1] | Should -Be 'write %root% ExpandString'
            $fixture.Events[2] | Should -Be 'write D:\a ExpandString'
            $fixture.Events[3] | Should -Be 'notify'
        }
        $fixture.Events.Clear()
        $fixture.InvalidMachine = $true
        (Invoke-PathRepair -Yes) | Should -Be 1
        $fixture.Events.Count | Should -Be 1
        $fixture.InvalidMachine = $false
        $fixture.Events.Clear()
        $fixture.ReadbackError = $true
        $fixture.NotifyDenied = $true
        (Invoke-PathRepair -Yes) | Should -Be 1
        $fixture.Events[-1] | Should -Be 'notify'
        $fixture.Message | Should -Match 'Verification failed after commit.*Notification timeout.*Sign out and back in.*Backup:'
    }
    It 'preserves raw registry data and rejects non-string registry types' {
        $fakeKey = [pscustomobject]@{ Value = '%SystemRoot%\x'; Kind = [Microsoft.Win32.RegistryValueKind]::ExpandString; Closed = 0 }
        $fakeKey | Add-Member ScriptMethod GetValueNames { @('Path') }
        $fakeKey | Add-Member ScriptMethod GetValueKind { $this.Kind }
        $fakeKey | Add-Member ScriptMethod GetValue {
            if ($args[2] -ne [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames) { throw 'Unexpected expansion' }
            $this.Value
        }
        $fakeKey | Add-Member ScriptMethod SetValue { $this.Value = $args[1]; $this.Kind = $args[2] }
        $fakeKey | Add-Member ScriptMethod Close { $this.Closed++ }
        function Open-PathKey { return $fakeKey }
        $rootKey = [Microsoft.Win32.Registry]::CurrentUser
        (Get-PathState $rootKey Environment).Value | Should -BeExactly '%SystemRoot%\x'
        Set-PathState $rootKey Environment ExpandString '%SystemRoot%\y'
        $fakeKey.Value | Should -BeExactly '%SystemRoot%\y'
        $fakeKey.Kind | Should -Be ([Microsoft.Win32.RegistryValueKind]::ExpandString)
        $expected = @{ Present = $true; Value = '%SystemRoot%\x'; Kind = $fakeKey.Kind }
        $commit = @{ Written = $false }
        { Set-PathState $rootKey Environment ExpandString 'other' -ExpectedState $expected -CommitState $commit } | Should -Throw '*changed since backup*'
        $commit.Written | Should -BeFalse
        $fakeKey.Value | Should -BeExactly '%SystemRoot%\y'
        $fakeKey.Kind = [Microsoft.Win32.RegistryValueKind]::Binary
        { Get-PathState $rootKey Environment } | Should -Throw '*Unsupported PATH registry type*'
        $fakeKey.Closed | Should -Be 4
    }
    It 'leaves missing and already clean user PATHs alone without inspecting machine state or prompting' {
        function Test-PathAdministrator { $false }
        function Open-PathKey { param($Root, $SubKey) $null = $Root; if ($SubKey -ne 'Environment') { throw 'Unexpected machine read' }; return $null }
        function Test-Path { $false }
        function New-Item {}
        function Write-RescueLog {}
        function Backup-PathState { param($Path, $Lines) $null = $Path; $Lines.Count | Should -Be 3 }
        function Set-PathState { throw 'Unexpected write' }
        function Read-Host { throw 'Unexpected prompt' }
        (Invoke-PathRepair) | Should -Be 0
        function Get-PathState { @{ Present = $true; Kind = 'String'; Value = 'C:\keep' } }
        (Invoke-PathRepair) | Should -Be 0
        (Repair-OnePath User ([Microsoft.Win32.Registry]::CurrentUser) Environment) | Should -BeFalse
    }
    It 'refuses empty, over-limit, or unverified registry writes' {
        $rootKey = [Microsoft.Win32.Registry]::CurrentUser
        function Get-PathState { @{ Value = ';;'; Kind = 'String'; Present = $true } }
        function Write-RescueLog {}
        $fixture = [pscustomobject]@{ Closed = $false }
        $fixture | Add-Member ScriptMethod GetValueNames { @() }
        $fixture | Add-Member ScriptMethod SetValue {}
        $fixture | Add-Member ScriptMethod GetValue { 'C:\OLD' }
        $fixture | Add-Member ScriptMethod Close { $this.Closed = $true }
        function Open-PathKey { $fixture }
        { Repair-OnePath User $rootKey Environment } | Should -Throw '*would be empty*'
        { Set-PathState $rootKey Environment String ('a' * 32768) } | Should -Throw '*environment limit*'
        $commit = @{ Written = $false }
        { Set-PathState $rootKey Environment String 'C:\old' -CommitState $commit } | Should -Throw '*does not match*'
        $commit.Written | Should -BeTrue
        $fixture.Closed | Should -BeTrue
    }
}

Describe 'Logging and native command boundaries' {
    It 'compares both effective CTLs with the corresponding synchronized cabinet members' {
        . (Join-Path $root 'powershell\repair_certificates.ps1')
        $work = [IO.Directory]::CreateDirectory((Join-Path $TestDrive 'CTL fixture')).FullName
        $stub = Join-Path $work 'extrac32.cmd'
        [IO.File]::WriteAllLines($stub, @('@echo off', 'if /I not "%~1"=="/Y" exit /b 8', 'if /I not "%~2"=="/L" exit /b 8',
                'if not exist "%~4" exit /b 7',
                'if /I "%~nx4"=="authrootstl.cab" exit /b 0',
                'if /I "%~nx4"=="disallowedcertstl.cab" exit /b 0', 'exit /b 8'))
        function Join-Path {
            param($Path, $ChildPath)
            if ($ChildPath -eq 'System32\extrac32.exe') { return $stub }
            [IO.Path]::Combine($Path, $ChildPath)
        }
        $fixture = @{ EncodedCtl = [byte[]](9, 7); DisallowedCertEncodedCtl = [byte[]](2, 1); Attempts = 0 }
        function Get-ItemProperty {
            param($LiteralPath)
            if ($LiteralPath -ne 'HKLM:\SOFTWARE\Microsoft\SystemCertificates\AuthRoot\AutoUpdate') {
                throw 'Unexpected cache lookup'
            }
            return $fixture
        }
        function Invoke-Certutil {
            param($Arguments)
            if (($Arguments -join '|') -ne '-f|-verifyCTL|AuthRoot') { throw 'Unexpected cache operation' }
            $fixture.Attempts++
            if ($fixture.RefreshAllowed) { $fixture.EncodedCtl = [byte[]](9, 7) }
        }
        foreach ($cab in 'authrootstl.cab', 'disallowedcertstl.cab') { [IO.File]::WriteAllBytes((Join-Path $work $cab), [byte[]](0)) }
        [IO.File]::WriteAllBytes((Join-Path $work 'authroot.stl'), $fixture.EncodedCtl)
        [IO.File]::WriteAllBytes((Join-Path $work 'disallowedcert.stl'), $fixture.DisallowedCertEncodedCtl)
        { Update-EffectiveTrustList $work 'AuthRootWU' } | Should -Not -Throw
        { Update-EffectiveTrustList $work 'DisallowedWU' } | Should -Not -Throw
        $fixture.Attempts | Should -Be 0
        $fixture.EncodedCtl = [byte[]](9, 8)
        { Update-EffectiveTrustList $work 'AuthRootWU' } | Should -Throw '*does not match*'
        $fixture.RefreshAllowed = $true
        { Update-EffectiveTrustList $work 'AuthRootWU' } | Should -Not -Throw
        $fixture.Attempts | Should -Be 2
        [IO.File]::Delete((Join-Path $work 'disallowedcertstl.cab'))
        { Update-EffectiveTrustList $work 'DisallowedWU' } | Should -Throw '*Cannot extract*'
    }

    It 'extracts the CTL member from the cabinet instead of copying the cabinet' {
        . (Join-Path $root 'powershell\repair_certificates.ps1')
        $work = [IO.Directory]::CreateDirectory((Join-Path $TestDrive 'realcab')).FullName
        $member = Join-Path $work 'authroot.stl'
        $payload = [byte[]](9, 7, 5)
        [IO.File]::WriteAllBytes($member, $payload)
        $cab = Join-Path $work 'authrootstl.cab'
        $make = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\makecab.exe') -ArgumentList @($member, $cab) -Wait -PassThru -WindowStyle Hidden
        $make.ExitCode | Should -Be 0
        Remove-Item -LiteralPath $member
        $fixture = @{ EncodedCtl = $payload }
        function Get-ItemProperty {
            param($LiteralPath)
            if ($LiteralPath -ne 'HKLM:\SOFTWARE\Microsoft\SystemCertificates\AuthRoot\AutoUpdate') {
                throw 'Unexpected cache lookup'
            }
            return $fixture
        }
        function Invoke-Certutil { throw 'cache refresh should not run when the lists match' }
        { Update-EffectiveTrustList $work 'AuthRootWU' } | Should -Not -Throw
        [IO.File]::ReadAllBytes($member) | Should -Be $payload
    }
    It 'requires a successful ICMP status and always disposes the probe' {
        . (Join-Path $root 'powershell\repair_network_issues.ps1')
        $fixture = [pscustomobject]@{ Result = 'TimedOut'; Disposed = $false }
        $fixture | Add-Member ScriptMethod Send {
            if ($args[0] -ne '1.1.1.1' -or $args[1] -ne 2000) { throw 'Unexpected probe' }
            if ($this.Result -eq 'throw') { throw 'Fixture network exception' }
            [pscustomobject]@{ Status = [Net.NetworkInformation.IPStatus]$this.Result }
        }
        $fixture | Add-Member ScriptMethod Dispose { $this.Disposed = $true }
        function New-Object { $fixture }
        foreach ($result in 'TimedOut', 'Success', 'DestinationHostUnreachable') {
            $fixture.Result = $result
            (Test-RescueConnectivity) | Should -Be ($result -eq 'Success')
            $fixture.Disposed | Should -BeTrue
            $fixture.Disposed = $false
        }
        $fixture.Result = 'throw'
        { Test-RescueConnectivity } | Should -Throw '*Fixture network exception*'
        $fixture.Disposed | Should -BeTrue
    }
    It 'creates a restricted account-only log directory and stops on ACL failure' {
        . (Join-Path $root 'powershell\repair_user_account_issues.ps1')
        $fixture = @{ Denied = $false; Directory = ''; Log = ''; Entries = @() }
        function Test-Path { $false }
        function New-Item { param($Path) $fixture.Directory = $Path }
        function Set-Acl {
            param($LiteralPath, $AclObject)
            if ($fixture.Denied) { throw 'Fixture ACL denied' }
            $LiteralPath | Should -Be $fixture.Directory
            $AclObject.AreAccessRulesProtected | Should -BeTrue
            $fixture.Entries = @($AclObject.GetAccessRules($true, $false, [Security.Principal.SecurityIdentifier]) |
                    ForEach-Object { $_.IdentityReference.Value })
        }
        function Add-Content { param($LiteralPath, $Value) $fixture.Log = "$LiteralPath $Value" }
        function Write-Host {}
        Start-RescueLog
        $fixture.Directory | Should -Match '\\WindowsRescue\\UserAccounts$'
        $fixture.Entries | Should -Contain 'S-1-5-18'
        $fixture.Entries | Should -Contain 'S-1-5-32-544'
        Write-RescueLog INFO 'fixture account report'
        $fixture.Log | Should -Match '\\UserAccounts\\user_accounts_.*fixture account report'
        $fixture.Denied = $true
        { Start-RescueLog } | Should -Throw '*Fixture ACL denied*'
    }
    It 'records actual log messages from <_> without touching the event log or host filesystem' -ForEach @(
        'repair_network_issues', 'repair_security_issues', 'repair_certificates', 'repair_path'
    ) {
        $name = $_
        . (Join-Path $root "powershell\$name.ps1")
        $fixture = @{ Record = ''; Directory = '' }
        function Test-Path { $false }
        function New-Item { param($Path) $fixture.Directory = $Path }
        function Add-Content { param($LiteralPath, $Value) $fixture.Record = "$LiteralPath $Value" }
        function Write-Host {}
        if ($name -in 'repair_network_issues', 'repair_security_issues') {
            Start-RescueLog
            $fixture.Directory | Should -Match '\\Logs\\WindowsRescue$'
        }
        else { $script:RescueLog = 'fixture' }
        Write-RescueLog ERROR 'fixture diagnostic'
        $fixture.Record | Should -Match '\[ERROR\] fixture diagnostic'
    }
    It 'honors native status and stderr from a fixture executable' {
        $scriptPath = Join-Path $TestDrive 'native probe.cmd'
        [IO.File]::WriteAllLines($scriptPath, @('@echo off', 'echo diagnostic 1>&2', 'echo output', 'exit /b %1'))
        . (Join-Path $root 'powershell\repair_network_issues.ps1')
        $result = Invoke-Native $scriptPath @('7')
        $result.ExitCode | Should -Be 7
        $result.Output | Should -Match 'output'
        . (Join-Path $root 'powershell\repair_certificates.ps1')
        function Join-Path { $scriptPath }
        function Write-RescueLog {}
        { Invoke-Certutil @('9') } | Should -Throw '*exit code 9*'
        try { Invoke-Certutil @('-2146893807'); throw 'Missing failure' }
        catch { $_.Exception.Data['CertutilExitCode'] | Should -Be -2146893807 }
        { Invoke-Certutil @('0') } | Should -Not -Throw
    }
}
