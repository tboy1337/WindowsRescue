# No tuning entry point is run against the host. Native batch preview tests
# use a synthetic Windows root, and optimizer write boundaries are stubbed.
BeforeAll {
    . (Join-Path $PSScriptRoot 'RepairTestHelpers.ps1')
    $script:Root = Get-RescueRoot
    function Invoke-TuningBatch {
        param([string]$Path, [string]$Options, [hashtable]$Environment = @{})
        $info = [Diagnostics.ProcessStartInfo]::new()
        $info.FileName = "$env:SystemRoot\System32\cmd.exe"
        $info.Arguments = '/d /c ""{0}" {1}"' -f $Path, $Options
        $info.UseShellExecute = $false
        $info.RedirectStandardOutput = $true
        $info.RedirectStandardError = $true
        foreach ($name in $Environment.Keys) { $info.EnvironmentVariables[$name] = $Environment[$name] }
        $p = [Diagnostics.Process]::Start($info)
        try {
            $stdout = $p.StandardOutput.ReadToEndAsync()
            $stderr = $p.StandardError.ReadToEndAsync()
            if (-not $p.WaitForExit(20000)) { $p.Kill(); throw 'Batch test timed out' }
            [pscustomobject]@{ Code = $p.ExitCode; Text = $stdout.Result + $stderr.Result }
        } finally { $p.Dispose() }
    }
}

Describe 'Standalone tuning entry points' {
    It 'previews <Name> without admin checks, writes or pauses' -ForEach @(
        @{ Name = 'harden_windows.cmd'; Options = '/quiet /dryrun /skip:services'; Expected = 'Would run DEFENDER' }
        @{ Name = 'Misc\enable_long_paths.cmd'; Options = '/dryrun'; Expected = 'LongPathsEnabled' }
        @{ Name = 'enable_ultimate_performance.cmd'; Options = '/dryrun'; Expected = 'Ultimate Performance' }
    ) {
        $null = [IO.Directory]::CreateDirectory((Join-Path $TestDrive 'System32'))
        $r = Invoke-TuningBatch (Join-Path $script:Root $Name) $Options @{ SystemRoot = $TestDrive; PATH = '' }
        $r.Code | Should -Be 0
        $r.Text | Should -Match $Expected
        $r.Text | Should -Not -Match 'Would run SERVICES'
        @(Get-ChildItem $TestDrive -Recurse -File).Count | Should -Be 0
    }

    It 'rejects unknown hardening switches before checking elevation' {
        $null = [IO.Directory]::CreateDirectory((Join-Path $TestDrive 'System32'))
        $r = Invoke-TuningBatch (Join-Path $script:Root 'harden_windows.cmd') '/skip:misspelled' @{ SystemRoot = $TestDrive; PATH = '' }
        $r.Code | Should -Be 1
        $r.Text | Should -Match 'Unknown or invalid'
    }

    It 'extracts the optimizer payload, runs it with -File, and propagates its exit' {
        $text = [IO.File]::ReadAllText((Join-Path $script:Root 'optimize_windows.cmd'))
        Assert-RescueExtractionBranch $text
        $parts = $text -split '(?m)^:WR_PAYLOAD\r?\n', 2
        $parts.Count | Should -Be 2
        $parts[1] | Should -BeExactly ([IO.File]::ReadAllText((Join-Path $script:Root 'powershell\optimize_windows.ps1')))
        $copy = Join-Path $TestDrive 'test & tune.cmd'
        [IO.File]::WriteAllText($copy, $parts[0] + ":WR_PAYLOAD`r`n" + 'if (($args -join '' '') -eq ''/help'') { exit 8 }; if (($args -join '' '') -ne ''/undo /dryrun /nopause'') { exit 9 }; exit 37')
        (Invoke-TuningBatch $copy '/undo /dryrun /nopause' @{ TEMP = 'Z:\absent'; WINDOWSRESCUE_EXTRACT = '' }).Code | Should -Be 37
        (Invoke-TuningBatch $copy '/?' @{ WINDOWSRESCUE_EXTRACT = '' }).Code | Should -Be 8
        $dest = Join-Path $TestDrive 'existing.ps1'
        [IO.File]::WriteAllText($dest, 'keep')
        (Invoke-TuningBatch $copy '' @{ WINDOWSRESCUE_EXTRACT = $dest }).Code | Should -Not -Be 0
        [IO.File]::ReadAllText($dest) | Should -BeExactly 'keep'
    }

    It 'rejects explicit empty tokens in <Name> before any native work' -ForEach @(
        @{ Name='harden_windows.cmd'; ArgsText='"" "" /dryrun'; Code=1 }
        @{ Name='optimize_windows.cmd'; ArgsText='/undo /nopause "" "" /dryrun'; Code=2 }
        @{ Name='enable_ultimate_performance.cmd'; ArgsText='/dryrun "" extra'; Code=2 }
        @{ Name='Misc\enable_long_paths.cmd'; ArgsText='/dryrun "" extra'; Code=2 }
    ) {
        $null = [IO.Directory]::CreateDirectory((Join-Path $TestDrive 'System32'))
        (Invoke-TuningBatch (Join-Path $script:Root $Name) $ArgsText @{ SystemRoot=$TestDrive; PATH='' }).Code | Should -Be $Code
    }

    It 'reuses its own plan and skips an already-correct long-path value' {
        $win = Join-Path $TestDrive 'fake Windows'
        $bin = Join-Path $win 'System32'
        $psbin = [IO.Directory]::CreateDirectory((Join-Path $bin 'WindowsPowerShell\v1.0')).FullName
        $shim = Join-Path $bin 'fltmc.exe'
        Add-Type -OutputAssembly $shim -OutputType ConsoleApplication -TypeDefinition @'
using System;
using System.IO;
public class TuningCommandFixture {
    public static int Main(string[] args) {
        string file = System.Reflection.Assembly.GetExecutingAssembly().Location;
        string name = Path.GetFileNameWithoutExtension(file).ToLowerInvariant();
        string root = Environment.GetEnvironmentVariable("WR_TEST_DIR");
        if (name == "fltmc") return 0;
        string tag = Path.Combine(root, "tag");
        if (name == "powershell") {
            if (String.Join(" ",args).Contains("Get-ItemPropertyValue")) return File.Exists(tag) ? 0 : 1;
            return 0;
        }
        string plan = Path.Combine(root, "plan");
        string calls = Path.Combine(root, "calls");
        File.AppendAllText(calls, name + " " + String.Join(" ", args) + Environment.NewLine);
        if (name == "powercfg") {
            if (args[0] == "/query") return File.Exists(plan) && File.ReadAllText(plan) == args[1] ? 0 : 1;
            if (args[0] == "/duplicatescheme") { File.WriteAllText(plan, args[2]); return 0; }
            if (args[0] == "/changename") { File.WriteAllText(tag, args[3]); return 0; }
            if (args[0] == "/setactive") return File.ReadAllText(plan) == args[1] ? 0 : 1;
        }
        if (name == "reg" && args[0] == "query") {
            Console.WriteLine("    LongPathsEnabled    REG_DWORD    0x1"); return 0;
        }
        return 9;
    }
}
'@
        foreach ($target in @("$bin\reg.exe","$bin\powercfg.exe","$psbin\powershell.exe")) { [IO.File]::Copy($shim, $target) }
        $sandbox = @{ SystemRoot = $win; PATH = $bin; WR_TEST_DIR = $win }
        1..2 | ForEach-Object {
            (Invoke-TuningBatch (Join-Path $script:Root 'enable_ultimate_performance.cmd') '' $sandbox).Code | Should -Be 0
        }
        [IO.File]::Delete((Join-Path $win 'tag'))
        (Invoke-TuningBatch (Join-Path $script:Root 'enable_ultimate_performance.cmd') '' $sandbox).Code | Should -Be 1
        $long = Invoke-TuningBatch (Join-Path $script:Root 'Misc\enable_long_paths.cmd') '' $sandbox
        $long.Code | Should -Be 0
        $long.Text | Should -Match 'already enabled'
        $calls = [IO.File]::ReadAllText((Join-Path $win 'calls'))
        [regex]::Matches($calls, '/duplicatescheme').Count | Should -Be 1
        [regex]::Matches($calls, '/setactive').Count | Should -Be 2
        $calls | Should -Not -Match 'reg add'
    }
}

Describe 'Optimizer rollback and preflight' {
    BeforeEach {
        $moduleName = Import-RescueScriptFunction (Join-Path $script:Root 'powershell\optimize_windows.ps1') TuningSafety
        $script:Tuning = Get-Module $moduleName
        & $script:Tuning {
            $script:Baseline = [Collections.Generic.List[object]]::new()
            $script:Results = [Collections.Generic.List[object]]::new()
            $script:Opt = @{ DryRun = $false }
            $script:SecureState = $false
            $script:PowerSchemesToApply = @{}
            $script:LogFile = $null
            function script:Write-Log {}
            function script:Set-RegistryValueRaw { throw 'Unexpected registry write' }
            function script:Get-RegistryValueState { throw 'Unexpected registry read' }
            function script:Get-BaselineMachineId { [guid]'58d0e35f-c2c7-49b6-b476-9379e2b714aa' }
            function script:Remove-RegistryValueRaw { throw 'Unexpected registry removal' }
            function script:Invoke-Native { throw 'Unexpected native call' }
        }
        $script:CaseDir = [IO.Directory]::CreateDirectory((Join-Path $TestDrive ([guid]::NewGuid().ToString()))).FullName
        Set-RescueScriptVariable TuningSafety AppDir $script:CaseDir
        Set-RescueScriptVariable TuningSafety BaselineFile (Join-Path $script:CaseDir 'baseline.json')
    }
    AfterEach { Remove-Module TuningSafety -Force }

    It 'retains the first value across atomic saves and a fresh import' {
        & $script:Tuning {
            foreach ($pair in @(@('a',14),@('b',20),@('a',99))) {
                Add-Baseline @{ Key = 'Reg|LocalMachine|test|' + $pair[0]; Type = 'Registry'; Hive = 'LocalMachine'; SubKey = 'test'
                    Name = $pair[0]; Existed = $true; Kind = 'DWord'; Value = $pair[1] }
            }
        }
        $fresh = Import-RescueScriptFunction (Join-Path $script:Root 'powershell\optimize_windows.ps1') TuningFresh
        try {
            Set-RescueScriptVariable TuningFresh BaselineFile (Join-Path $script:CaseDir 'baseline.json')
            Set-RescueCommand TuningFresh Get-BaselineMachineId { [guid]'58d0e35f-c2c7-49b6-b476-9379e2b714aa' }
            $values = & (Get-Module $fresh) { Import-Baseline; $script:Baseline.Value }
        } finally { Remove-Module $fresh -Force }
        ($values -join ',') | Should -Be '14,20'
    }

    It 'accepts a renamed installation but rejects a foreign identifier' {
        & $script:Tuning {
            Save-Baseline
            $doc = [IO.File]::ReadAllText($script:BaselineFile) | ConvertFrom-Json
            $doc.Computer = 'old-name'
            [IO.File]::WriteAllText($script:BaselineFile, ($doc | ConvertTo-Json))
            { Import-Baseline } | Should -Not -Throw
            $doc.MachineId = [guid]::NewGuid().ToString()
            [IO.File]::WriteAllText($script:BaselineFile, ($doc | ConvertTo-Json))
            { Import-Baseline } | Should -Throw '*different Windows installation*'
        }
    }

    It 'checks a local rename event before accepting an old name-only baseline' {
        & $script:Tuning {
            function Get-WinEvent { [pscustomobject]@{Properties=@(@{Value='old-name'},@{Value=[Environment]::MachineName})} }
            $doc = @{ Computer='old-name'; Updated='2020-01-01T12:00:00Z' }
            Test-LegacyBaselineComputer $doc | Should -BeTrue
            $doc.Computer = 'different'
            Test-LegacyBaselineComputer $doc | Should -BeFalse
        }
    }

    It 'does not mutate an adapter on the strength of a name-only record' {
        & $script:Tuning {
            $script:Baseline.Add([pscustomobject]@{Key='Nic|Ethernet'})
            { Add-Baseline @{Type='Nic'; Key='Nic|new-guid'; Name='Ethernet'} } | Should -Throw '*name-only*'
            $script:Baseline.Count | Should -Be 1
        }
    }

    It 'reports when adapter inspection needs an elevated preview' {
        & $script:Tuning {
            $script:IsPortable = $false
            $script:Opt.DryRun = $true
            function Test-Elevated { $false }
            function Get-NetAdapter { throw 'Must not enumerate' }
            Invoke-StepNicPower
            $script:Results[0].Status | Should -Be 'Skipped'
            $script:Results[0].Detail | Should -Match 'elevated dry run'
        }
    }

    It 'reads and verifies a renamed hidden adapter with the same GUID' {
        & $script:Tuning {
            $script:readCount = 0
            $guid = [guid]::NewGuid()
            function Get-NetAdapter { param([switch]$IncludeHidden); if ($IncludeHidden) { [pscustomobject]@{ InterfaceGuid=$guid; Name='renamed' } } }
            function Get-NetAdapterPowerManagement {
                param($Name,[switch]$IncludeHidden)
                if (-not $IncludeHidden -or $Name -ne 'renamed') { throw 'Wrong adapter scope' }
                $script:readCount++
                [pscustomobject]@{AllowComputerToTurnOffDevice=@('Disabled','Enabled')[$script:readCount - 1]}
            }
            function Set-NetAdapterPowerManagement {}
            Restore-NicEntry ([pscustomobject]@{ Name='original'; Value='Enabled'; InterfaceGuid=$guid })
            $script:readCount | Should -Be 2
        }
    }

    It 'retries a prior incomplete SysMain stop without replacing the original baseline' {
        & $script:Tuning {
            $script:RamGb = 16
            $script:State = 'Running'
            function Get-SystemDriveMediaType { 'SSD' }
            function Get-CimInstance { [pscustomobject]@{StartMode='Disabled';State=$script:State} }
            function Stop-Service { $script:State='Stopped' }
            function Set-ServiceStartMode { throw 'Startup type is already disabled' }
            $script:Baseline.Add([pscustomobject]@{Key='Service|SysMain';StartMode='Auto'})
            Invoke-StepSysMain
            $script:Results[0].Status | Should -Be 'Applied'
            $script:Baseline[0].StartMode | Should -Be 'Auto'
            Invoke-StepSysMain
            $script:Results[1].Status | Should -Be 'Skipped'
        }
    }

    It 'does not treat an unpersisted entry as a usable backup on retry' {
        Set-RescueCommand TuningSafety Save-Baseline { throw 'disk full' }
        1..2 | ForEach-Object { { & $script:Tuning { Add-Baseline @{ Key = 'same' } } } | Should -Throw '*disk full*' }
        (& $script:Tuning { $script:Baseline.Count }) | Should -Be 0
    }

    It 'restores <Kind> without flattening its original type' -ForEach @(
        @{ Kind = 'Binary'; Value = @(0, 255); Expected = 'Byte[]' }
        @{ Kind = 'MultiString'; Value = @('first', 'second'); Expected = 'String[]' }
        @{ Kind = 'QWord'; Value = 3000000001; Expected = 'Int64' }
        @{ Kind = 'ExpandString'; Value = '%NOT_EXPANDED%'; Expected = 'String' }
    ) {
        Set-RescueCommand TuningSafety Set-RegistryValueRaw { param($Value,$Kind); $script:Readback = [pscustomobject]@{ Existed=$true; Kind=$Kind.ToString(); Value=$Value }; $Value.GetType().Name; $Value -join '|' }
        Set-RescueCommand TuningSafety Get-RegistryValueState { $script:Readback }
        $answer = & $script:Tuning { param($kind,$value)
            Restore-RegistryEntry ([pscustomobject]@{ Existed = $true; Hive = 'LocalMachine'; SubKey = 'test'; Name = 'before'; Kind = $kind; Value = $value })
        } $Kind $Value
        $answer[0] | Should -Be $Expected
        $answer[1] | Should -BeExactly ($Value -join '|')
    }

    It 'retains the original baseline when restoring a running service fails' {
        Set-RescueCommand TuningSafety Set-ServiceStartMode {}
        Set-RescueCommand TuningSafety Start-Service { throw 'start refused' }
        $status = & $script:Tuning {
            Add-Baseline @{ Key = 'Service|SysMain'; Type = 'Service'; StartMode = 'Auto'; Name = 'SysMain'; WasRunning = $true; Delayed = $true }
            Invoke-Undo
            $script:Results[0].Status
        }
        $status | Should -Be Failed
        Test-Path (Join-Path $script:CaseDir 'baseline.json') | Should -BeTrue
    }

    It 'does not replay completed changes after a partial rollback' {
        Set-RescueCommand TuningSafety Remove-RegistryValueRaw {}
        Set-RescueCommand TuningSafety Get-RegistryValueState { [pscustomobject]@{Existed=$false} }
        Set-RescueCommand TuningSafety Set-ServiceStartMode { throw 'service unavailable' }
        & $script:Tuning {
            Add-Baseline @{ Key = 'a'; Type = 'Registry'; Existed = $false; Hive = 'LocalMachine'; SubKey = 'test'; Name = 'test' }
            Add-Baseline @{ Key = 'Service|SysMain'; Type = 'Service'; StartMode = 'Manual'; Name = 'SysMain'; WasRunning = $false; Delayed = $false }
            Invoke-Undo
            Import-Baseline
            $script:Baseline.Count | Should -Be 1
            $script:Baseline[0].Key | Should -Be 'Service|SysMain'
        }
        $archived = @(Get-ChildItem $script:CaseDir -Filter 'baseline_partial_*.json')
        $archived.Count | Should -Be 1
        ([IO.File]::ReadAllText($archived[0].FullName) | ConvertFrom-Json).Items.Count | Should -Be 2
    }

    It 'refuses a silent registry restore failure and retains the undo record' {
        Set-RescueCommand TuningSafety Set-RegistryValueRaw {}
        Set-RescueCommand TuningSafety Get-RegistryValueState { [pscustomobject]@{Existed=$true; Kind='DWord'; Value=0} }
        & $script:Tuning {
            Add-Baseline @{ Key = 'a'; Type = 'Registry'; Existed = $true; Hive = 'LocalMachine'; SubKey = 'test'; Name = 'test'; Kind = 'DWord'; Value = 1 }
            Invoke-Undo
            $script:Results[0].Status | Should -Be Failed
        }
        Test-Path (Join-Path $script:CaseDir 'baseline.json') | Should -BeTrue
    }

    It 'rejects an ambiguous registry snapshot without treating its value as absent' {
        & $script:Tuning {
            Add-Baseline @{ Key = 'Reg|LocalMachine|test|v'; Type = 'Registry'; Hive = 'LocalMachine'; SubKey = 'test'; Name = 'v'; Existed = $null }
            { Import-Baseline } | Should -Throw '*Invalid registry*'
        }
        Test-Path (Join-Path $script:CaseDir 'baseline.json') | Should -BeTrue
    }

    It 'does not apply an old NIC setting to a replacement adapter' {
        Set-RescueCommand TuningSafety Get-NetAdapter { [pscustomobject]@{Name='same name'; InterfaceGuid=[guid]::Empty} }
        Set-RescueCommand TuningSafety Get-NetAdapterPowerManagement { throw 'Should not read the replacement' }
        Set-RescueCommand TuningSafety Set-NetAdapterPowerManagement { throw 'Should not mutate the replacement' }
        { & $script:Tuning { Restore-NicEntry ([pscustomobject]@{Name='same name'; InterfaceGuid=[guid]::NewGuid(); Value='Enabled'}) } } |
            Should -Throw '*Original adapter unavailable*'
    }

    It 'refuses a name-only NIC baseline restore' {
        Set-RescueCommand TuningSafety Get-NetAdapter { throw 'Must not enumerate without a GUID' }
        { & $script:Tuning { Restore-NicEntry ([pscustomobject]@{Name='same name'; Value='Enabled'}) } } |
            Should -Throw '*InterfaceGuid*'
    }

    It 'creates a restore point after enabling System Restore' {
        $sequence = & $script:Tuning {
            $script:restoreSeq = 1
            function script:Get-ComputerRestorePoint {
                if ($script:restoreSeq -le 0) { return @() }
                [pscustomobject]@{ SequenceNumber = $script:restoreSeq }
            }
            function script:Enable-ComputerRestore { param($Drive) $null = $Drive }
            function script:Checkpoint-Computer {
                param($Description, $RestorePointType)
                $null = $Description, $RestorePointType
                $script:restoreSeq = 2
            }
            New-TweakRestorePoint
        }
        $sequence | Should -Be 2
    }

    It 'retries the checkpoint after enabling System Restore' {
        $sequence = & $script:Tuning {
            $script:restoreSeq = 0
            $script:checkpointCalls = 0
            function script:Get-ComputerRestorePoint {
                if ($script:restoreSeq -le 0) { return @() }
                [pscustomobject]@{ SequenceNumber = $script:restoreSeq }
            }
            function script:Enable-ComputerRestore { param($Drive) $null = $Drive }
            function script:Checkpoint-Computer {
                param($Description, $RestorePointType)
                $null = $Description, $RestorePointType
                $script:checkpointCalls++
                if ($script:checkpointCalls -eq 1) { throw 'service cannot be started' }
                $script:restoreSeq = 4
            }
            New-TweakRestorePoint
        }
        $sequence | Should -Be 4
    }

    It 'reuses an existing restore point when Windows records no new checkpoint' {
        $sequence = & $script:Tuning {
            function script:Get-ComputerRestorePoint {
                [pscustomobject]@{ SequenceNumber = 7 }
            }
            function script:Enable-ComputerRestore { param($Drive) $null = $Drive }
            function script:Checkpoint-Computer {
                param($Description, $RestorePointType)
                $null = $Description, $RestorePointType
            }
            New-TweakRestorePoint
        }
        $sequence | Should -Be 7
    }

    It 'throws when System Restore cannot record any restore point' {
        {
            & $script:Tuning {
                function script:Get-ComputerRestorePoint { return @() }
                function script:Enable-ComputerRestore { param($Drive) $null = $Drive }
                function script:Checkpoint-Computer {
                    param($Description, $RestorePointType)
                    $null = $Description, $RestorePointType
                    throw 'service cannot be started'
                }
                New-TweakRestorePoint
            }
        } | Should -Throw '*service cannot be started*'
    }

    It 'returns the elevated child exit code to the unelevated caller' {
        & $script:Tuning {
            $script:CommandOptions = '/nopause'
            $script:Launcher = 'isolated.cmd'
            function script:Test-Elevated { return $false }
            function script:Get-CimInstance { [pscustomobject]@{ BuildNumber = 19045; ProductType = 1 } }
            function script:Start-Process { param([switch]$Wait,[switch]$PassThru); if (-not ($Wait -and $PassThru)) { throw 'Detached process' }; [pscustomobject]@{ExitCode = 5} }
            Invoke-Main
            $script:ExitCode | Should -Be 5
        }
    }

    It 'relaunches a .ps1 launcher with Windows PowerShell 5.1, not $PSHOME' {
        & $script:Tuning {
            $script:CommandOptions = '/nopause'
            $script:Launcher = 'D:\Git\WindowsRescue\powershell\optimize_windows.ps1'
            $script:seen = $null
            function script:Test-Elevated { return $false }
            function script:Get-CimInstance { [pscustomobject]@{ BuildNumber = 19045; ProductType = 1 } }
            function script:Start-Process {
                param($FilePath,[switch]$Wait,[switch]$PassThru)
                $script:seen = $FilePath
                if (-not ($Wait -and $PassThru)) { throw 'Detached process' }
                [pscustomobject]@{ExitCode = 0}
            }
            Invoke-Main
            $script:seen | Should -Be (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe')
            $script:ExitCode | Should -Be 0
        }
    }

    It 'runs dry-run undo without accessing writable state, prompting or restoring' {
        & $script:Tuning {
            $script:CommandOptions = '/dryrun /undo /noelevate'
            function script:Test-Elevated { throw 'elevation requested' }
            function script:Set-AdminOnlyDirectory { throw 'ACL mutation requested' }
            function script:Repair-PrivateStateFile { throw 'ACL mutation requested' }
            function script:Enter-SingleInstance { throw 'mutex requested' }
            function script:Get-CimInstance { [pscustomobject]@{ BuildNumber = 19045; ProductType = 1; Caption = 'Test'; TotalPhysicalMemory = 16GB } }
            function script:Test-PortableComputer { return $false }
            function script:Import-Baseline { $script:Baseline.Add([pscustomobject]@{ Key = 'old'; Type = 'Registry' }) }
            function script:Show-Summary {}
            Invoke-Main
            $script:Results[0].Status | Should -Be 'DryRun'
            $script:ExitCode | Should -Be 0
        }
        @(Get-ChildItem $script:CaseDir -Force).Count | Should -Be 0
    }

    It 'reseals prior-release baseline ownership before import' {
        & $script:Tuning {
            $script:CommandOptions = '/undo /nopause /noelevate'
            $script:sealed = New-Object System.Collections.Generic.List[string]
            function script:Test-Elevated { $true }
            function script:Enter-SingleInstance { $true }
            function script:Set-AdminOnlyDirectory {
                param($Path)
                $script:sealed.Add($Path)
            }
            function script:Repair-PrivateStateFile {
                param($Path)
                $script:sealed.Add($Path)
            }
            function script:Assert-PrivateStatePath { param($Path); throw "unexpected assert $Path" }
            function script:Get-CimInstance {
                [pscustomobject]@{ BuildNumber = 19045; ProductType = 1; Caption = 'Test'; TotalPhysicalMemory = 8GB }
            }
            function script:Test-PortableComputer { $false }
            function script:Import-Baseline {}
            function script:Invoke-Undo {}
            function script:Show-Summary {}
            [IO.File]::WriteAllText($script:BaselineFile, '{}')
            Invoke-Main
            $script:sealed | Should -Contain $script:AppDir
            $script:sealed | Should -Contain (Join-Path $script:AppDir 'logs')
            $script:sealed | Should -Contain $script:BaselineFile
            $script:ExitCode | Should -Be 0
        }
    }

    It 'refuses to reseal a state path with unexpected Allow grants' {
        & $script:Tuning {
            $dir = Join-Path $script:AppDir 'world'
            New-Item -ItemType Directory -Path $dir | Out-Null
            $acl = Get-Acl -LiteralPath $dir
            $users = New-Object System.Security.Principal.SecurityIdentifier 'S-1-5-32-545'
            $rule = New-Object System.Security.AccessControl.FileSystemAccessRule(
                $users,
                [System.Security.AccessControl.FileSystemRights]::Modify,
                'ContainerInherit,ObjectInherit',
                'None',
                'Allow'
            )
            $acl.AddAccessRule($rule)
            Set-Acl -LiteralPath $dir -AclObject $acl
            { Set-AdminOnlyDirectory -Path $dir } | Should -Throw '*Unexpected access grant*'
        }
    }
}

Describe 'Hardening decision points' {
    BeforeAll {
        $null = Import-RescueScriptFunction (Get-RescueScriptPath harden_windows.ps1) RescueHardenTuning
    }
    AfterAll {
        Remove-Module -Name RescueHardenTuning -Force -ErrorAction SilentlyContinue
    }
    It 'treats a failed <Helper> query as unknown, not false' -ForEach @(
        @{ Helper = 'Test-ComputerBattery' }, @{ Helper = 'Test-ComputerDomainJoined' }
    ) {
        $r = @(Invoke-RescueInline (Join-Path $script:Root "ps\$Helper.ps1") { function Get-CimInstance { throw 'CIM offline' } })
        $r[-1] | Should -Be 1
    }
    It 'does not reconfigure a disabled SMB1 server' {
        Set-RescueCommand RescueHardenTuning Get-SmbServerConfiguration { [pscustomobject]@{ EnableSMB1Protocol = $false } }
        Set-RescueCommand RescueHardenTuning Set-SmbServerConfiguration { throw 'unexpected write' }
        $r = & (Get-Module RescueHardenTuning) { Disable-HardenSmb1Server }
        $r | Should -Be 0
    }

    It 'records a failed snapshot without marking it usable' {
        $prior = $env:BACKUP_DIR
        $skip = $env:SKIP_DEFENDER
        try {
            $env:BACKUP_DIR = $TestDrive
            $env:SKIP_DEFENDER = $null
            Set-RescueCommand RescueHardenTuning Get-MpPreference { throw 'access denied' }
            Set-RescueCommand RescueHardenTuning Get-SmbServerConfiguration { [pscustomobject]@{ EnableSMB1Protocol = $false } }
            Set-RescueCommand RescueHardenTuning Get-WindowsOptionalFeature { [pscustomobject]@{ State = 'Disabled' } }
            Set-RescueCommand RescueHardenTuning Get-LocalUser { [pscustomobject]@{ Name = 'Guest' } }
            $r = & (Get-Module RescueHardenTuning) { Save-HardenPowerShellState }
            $r | Should -Be 1
            Test-Path (Join-Path $TestDrive 'Get-MpPreference.saved') | Should -BeFalse
            [IO.File]::ReadAllText((Join-Path $TestDrive 'prior_state_powershell.txt')) | Should -Match 'access denied'
        } finally { $env:BACKUP_DIR = $prior; $env:SKIP_DEFENDER = $skip }
    }
    It 'treats a missing NetBIOS method return value as failure' {
        Set-RescueCommand RescueHardenTuning Get-ChildItem {}
        Set-RescueCommand RescueHardenTuning Get-CimInstance { [pscustomobject]@{ Description = 'test'; TcpipNetbiosOptions = 0 } }
        Set-RescueCommand RescueHardenTuning Invoke-CimMethod { [pscustomobject]@{} }
        $r = @(& (Get-Module RescueHardenTuning) { Disable-HardenNetBt })
        $r[-1] | Should -Be 2
    }
    It 'corrects string-valued NetbiosOptions and reasserts the live setting' {
        Set-RescueCommand RescueHardenTuning Get-ChildItem {
            $key = [pscustomobject]@{ PSChildName='Tcpip_test'; PSPath='HKLM:\stub' }
            $key | Add-Member ScriptMethod GetValue { '2' }
            $key | Add-Member ScriptMethod GetValueKind { 'String' } -PassThru
        }
        Set-RescueCommand RescueHardenTuning Set-ItemProperty { param($Type); if ($Type -ne 'DWord') { throw 'Expected DWORD' }; 'registry called' }
        Set-RescueCommand RescueHardenTuning Get-CimInstance { [pscustomobject]@{ Description='test'; TcpipNetbiosOptions=2 } }
        Set-RescueCommand RescueHardenTuning Invoke-CimMethod { [pscustomobject]@{ ReturnValue=3 } }
        $r = @(& (Get-Module RescueHardenTuning) { Disable-HardenNetBt })
        $r | Should -Contain 'registry called'
        $r[-1] | Should -Be 2
    }

    It 'only writes preferences present in the successful backup' {
        $prior = $env:WR_DEFENDER_CAPTURE
        try {
            $env:WR_DEFENDER_CAPTURE = Join-Path $TestDrive 'prefs.saved'
            [IO.File]::WriteAllText($env:WR_DEFENDER_CAPTURE,'DisableRealtimeMonitoring')
            $env:RESCUE_DEFENDER_DISABLED = '1'
            Set-RescueCommand RescueHardenTuning Get-MpComputerStatus { [pscustomobject]@{AMServiceEnabled=$true; AMRunningMode='Normal'} }
            Set-RescueCommand RescueHardenTuning Get-MpPreference { [pscustomobject]@{DisableRealtimeMonitoring=($env:RESCUE_DEFENDER_DISABLED -eq '1');EnableNetworkProtection=0} }
            Set-RescueCommand RescueHardenTuning Set-MpPreference {
                [CmdletBinding()]param([bool]$DisableRealtimeMonitoring)
                $env:RESCUE_DEFENDER_DISABLED = $(if ($DisableRealtimeMonitoring) { '1' } else { '0' })
                'saved preference updated'
            }
            $r = @(& (Get-Module RescueHardenTuning) { Set-HardenDefender })
            $r | Should -Contain 'saved preference updated'
            $r[-1] | Should -Be 2
        } finally { $env:WR_DEFENDER_CAPTURE = $prior }
    }
    It 'gates each section jump and new registry writes on successful snapshots' {
        $launcher = [IO.File]::ReadAllText((Join-Path $script:Root 'harden_windows.cmd'))
        $payload = [IO.File]::ReadAllText((Join-Path $script:Root 'powershell\harden_windows.ps1'))
        $launcher | Should -Not -Match '(?im)^if defined SKIP_.* & goto'
        $payload | Should -Match 'Registry backup failed'
        $payload | Should -Match 'Could not back up'
        $payload | Should -Match 'Firewall backup failed; firewall changes withheld'
        $payload | Should -Match 'SKIP_FIREWALL'
    }
}
