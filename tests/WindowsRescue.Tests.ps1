# Static and pure-function checks. These tests do not run chkdsk, DISM, cleanmgr,
# netsh resets, winget upgrade, Store repair, or the hardening changes.
$ErrorActionPreference = 'Stop'

BeforeDiscovery {
    . (Join-Path $PSScriptRoot 'RepairTestHelpers.ps1')
    $pairs = @(Get-RescuePayloadPair)
    if (-not $pairs.Count) { throw 'No standalone PowerShell payloads discovered.' }
}

BeforeAll {
    . (Join-Path $PSScriptRoot 'RepairTestHelpers.ps1')
    $script:Root = Get-RescueRoot
    $script:priorEnvironment = @{}
    foreach ($key in 'SKIP_DEFENDER','SKIP_SMB','SKIP_GUEST','RESCUE_IMPORTED','WINGET_LOG','TTS_MESSAGE','BACKUP_DIR','RESCUE_GUEST_CALLED','RESCUE_NETBIOS','WR_DEFENDER_CAPTURE') {
        $script:priorEnvironment[$key] = [Environment]::GetEnvironmentVariable($key)
        [Environment]::SetEnvironmentVariable($key, $null)
    }
}

AfterAll {
    foreach ($key in $script:priorEnvironment.Keys) {
        [Environment]::SetEnvironmentVariable($key, $script:priorEnvironment[$key])
    }
}

Describe 'Checked-in scripts match the batch files' {
    It 'includes orphan wrappers and orphan decoded scripts in discovery' {
        $root = [IO.Directory]::CreateDirectory((Join-Path $TestDrive 'inventory')).FullName
        $null = [IO.Directory]::CreateDirectory((Join-Path $root 'powershell'))
        $null = [IO.Directory]::CreateDirectory((Join-Path $root 'Misc'))
        [IO.File]::WriteAllText((Join-Path $root 'standalone.cmd'), ":WR_PAYLOAD`r`n")
        [IO.File]::WriteAllText((Join-Path $root 'optimizer.cmd'), ":WR_PAYLOAD`r`n")
        [IO.File]::WriteAllText((Join-Path $root 'powershell\decoded.ps1'), '')
        [IO.File]::WriteAllText((Join-Path $root 'Misc\other.ps1'), '')
        [IO.File]::WriteAllText((Join-Path $root 'Misc\wrapped.cmd'), ":WR_PAYLOAD`r`n")
        $pairs = @(Get-RescuePayloadPair $root)
        $pairs.Name | Should -Be @('decoded.cmd', 'Misc\wrapped.cmd', 'optimizer.cmd', 'standalone.cmd')
        ($pairs | Where-Object Name -eq 'Misc\wrapped.cmd').Copy |
            Should -Be (Join-Path $root 'powershell\wrapped.ps1')
    }

    It 'extracts <Name> byte-for-byte without running its payload' -ForEach $pairs {
        $directory = [IO.Directory]::CreateDirectory((Join-Path $TestDrive ("space & " + [guid]::NewGuid()))).FullName
        $staged = Join-Path $directory ([IO.Path]::GetFileName($Command))
        [IO.File]::Copy($Command, $staged)
        $text = [IO.File]::ReadAllText($staged)
        Assert-RescueExtractionBranch $text
        $launcher = ($text -split '(?im)^:WR_PAYLOAD\s*$', 2)[0]
        $launcher | Should -Not -Match ([regex]::Escape([IO.Path]::GetFileName($Copy)))
        $expected = (Get-FileHash -LiteralPath $Copy).Hash
        $dest = Join-Path $directory 'decoded script.ps1'
        $environment = @{ WINDOWSRESCUE_EXTRACT = $dest; PATH = ''; TEMP = $directory; SystemRoot = [Environment]::GetFolderPath('Windows') }
        Invoke-RescueTestProcess (Join-Path ([Environment]::SystemDirectory) 'cmd.exe') ('/d /v:off /s /c ""{0}""' -f $staged) $directory $environment | Should -Be 0
        (Get-FileHash -LiteralPath $dest).Hash | Should -BeExactly $expected
        [IO.File]::WriteAllText($dest, 'keep')
        Invoke-RescueTestProcess (Join-Path ([Environment]::SystemDirectory) 'cmd.exe') ('/d /v:off /s /c ""{0}""' -f $staged) $directory $environment | Should -Not -Be 0
        [IO.File]::ReadAllText($dest) | Should -BeExactly 'keep'
    }

    It 'rejects unsafe extraction paths before any process starts' {
        $text = [IO.File]::ReadAllText((Join-Path $script:Root 'repair_path.cmd'))
        foreach ($modified in @(
            $text.Replace('if defined WINDOWSRESCUE_EXTRACT', 'if not defined WINDOWSRESCUE_EXTRACT'),
            $text.Replace('if defined WINDOWSRESCUE_EXTRACT', "call :stage_payload`r`nif defined WINDOWSRESCUE_EXTRACT"),
            $text.Replace('rem The extraction gate requires this caller-supplied path.', 'rem The extraction gate requires this caller-supplied path. & call :stage_payload'),
            $text.Replace('call :extract_payload', 'call :stage_payload'),
            $text.Replace('-ExecutionPolicy RemoteSigned -File', '-File')
        )) { { Assert-RescueExtractionBranch $modified } | Should -Throw }
        $optimizer = [IO.File]::ReadAllText((Join-Path $script:Root 'optimize_windows.cmd'))
        { Assert-RescueExtractionBranch ($optimizer.Replace('CreateNew', 'Create')) } | Should -Throw
    }

    It 'fails closed when the staging directory cannot be created' {
        $directory = [IO.Directory]::CreateDirectory((Join-Path $TestDrive 'stage-fail')).FullName
        $fake = [IO.Directory]::CreateDirectory((Join-Path $directory 'Windows')).FullName
        $null = New-Item -ItemType Junction -Path (Join-Path $fake 'System32') -Target ([Environment]::SystemDirectory)
        [IO.File]::WriteAllText((Join-Path $fake 'Logs'), 'not a directory')
        $staged = Join-Path $directory 'repair_path.cmd'
        [IO.File]::Copy((Join-Path $script:Root 'repair_path.cmd'), $staged)
        $environment = @{
            PATH = ''
            TEMP = $directory
            LOCALAPPDATA = (Join-Path $directory 'missing-local')
            SystemRoot = $fake
            WINDOWSRESCUE_EXTRACT = ''
        }
        [IO.File]::WriteAllText((Join-Path $directory 'missing-local'), 'not a directory')
        Invoke-RescueTestProcess (Join-Path ([Environment]::SystemDirectory) 'cmd.exe') ('/d /v:off /s /c ""{0}""' -f $staged) $directory $environment | Should -Not -Be 0
        @(Get-ChildItem -LiteralPath $directory -Filter '*.ps1' -File -Recurse -ErrorAction SilentlyContinue).Count | Should -Be 0
    }
}

Describe 'Inline commands match the batch files' {
    It 'keeps one checked-in script for every -Command string' {
        $commands = @(Get-ChildItem -LiteralPath $script:Root -Filter '*.cmd' -File -Recurse)
        $payloads = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
        foreach ($command in $commands) {
            foreach ($payload in @(Get-EmbeddedCommandText -CommandPath $command.FullName)) {
                [void]$payloads.Add($payload)
            }
        }
        $copies = @(Get-ChildItem -LiteralPath (Join-Path $script:Root 'ps') -Filter '*.ps1' -File)
        $texts = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
        foreach ($copy in $copies) {
            $text = [System.IO.File]::ReadAllText($copy.FullName).TrimEnd("`r", "`n")
            $texts.Add($text) | Should -BeTrue -Because "$($copy.Name) must not duplicate another mirror"
            $payloads.Contains($text) | Should -BeTrue -Because "$($copy.Name) must match an inline command"
        }
        foreach ($payload in $payloads) {
            $texts.Contains($payload) | Should -BeTrue -Because "a mirror is required for: $payload"
        }
    }
}

Describe 'Batch files still embed their PowerShell' {
    It 'keeps update elevation inline and the Store launcher unelevated' {
        $update = [System.IO.File]::ReadAllText((Join-Path $script:Root 'update_windows.cmd'))
        $store = [System.IO.File]::ReadAllText((Join-Path $script:Root 'update_windows_store.cmd'))
        $harden = [System.IO.File]::ReadAllText((Join-Path $script:Root 'harden_windows.cmd'))
        $update | Should -Match '-Command "'
        ($store -split '(?m)^:WR_PAYLOAD', 2)[0] | Should -Not -Match 'RunAs|Request-ProcessElevation|Administrator privileges'
        $harden | Should -Match 'Checkpoint-Computer'
        $update | Should -Not -Match 'Request-ProcessElevation\.ps1'
        $harden | Should -Not -Match 'Harden-SaveState\.ps1'
        $harden | Should -Match ':WR_PAYLOAD'
        $store | Should -Match '-ExecutionPolicy RemoteSigned -File'
    }
}

Describe 'Winget update result codes' {
    It 'treats both forms of 0x8A15002B as no applicable update' {
        $unsigned = [uint32]::Parse('8A15002B', [Globalization.NumberStyles]::AllowHexSpecifier)
        $signed = [BitConverter]::ToInt32([BitConverter]::GetBytes($unsigned), 0)
        $unsigned | Should -Be 2316632107
        $signed | Should -Be -1978335189
        $cmd = Get-Content -LiteralPath (Join-Path $script:Root 'update_windows_programs.cmd') -Raw
        $cmd | Should -Match '-1978335189'
        $cmd | Should -Match '2316632107'
        $cmd | Should -Not -Match '2316135511'
    }
}

Describe 'PATH cleaner' {
    BeforeAll {
        . (Get-RescueScriptPath -Name 'repair_path.ps1')
    }

    It 'drops empty entries and case-insensitive duplicates and keeps a missing folder' {
        $missing = 'C:\WindowsRescueMissingPath_zzz'
        $value = "C:\Windows;c:\windows;;$missing;%SystemRoot%\System32"
        $cleaned = Repair-PathValue -Value $value
        $cleaned.EmptyRemoved | Should -Be 1
        $cleaned.DuplicatesRemoved | Should -Be 1
        $cleaned.Entries | Should -Contain 'C:\Windows'
        $cleaned.Entries | Should -Contain $missing
        $cleaned.MissingKept | Should -Contain $missing
        $cleaned.Value | Should -Be "C:\Windows;$missing;%SystemRoot%\System32"
    }

    It 'strips quotes and a trailing slash' {
        $cleaned = Repair-PathValue -Value '"C:\Windows" ; C:\Windows\System32\'
        $cleaned.Value | Should -Be 'C:\Windows;C:\Windows\System32'
        $cleaned.EmptyRemoved | Should -Be 0
    }

    It 'keeps a missing folder whose name contains an environment variable' {
        $entry = '%SystemRoot%\WindowsRescueMissingPath_zzz'
        $cleaned = Repair-PathValue -Value $entry
        $cleaned.Value | Should -Be $entry
        $cleaned.MissingKept | Should -Contain $entry
        $cleaned.Changed | Should -BeFalse
    }

    It 'treats a null or empty PATH as already clean' {
        (Repair-PathValue -Value $null).Value | Should -Be ''
        (Repair-PathValue -Value '').Changed | Should -BeFalse
    }

    It 'preserves REG_EXPAND_SZ when the value is written and read back' {
        $rootKey = [Microsoft.Win32.Registry]::CurrentUser
        $sub = 'Software\WindowsRescuePathTest_' + [guid]::NewGuid()
        try {
            Set-PathState -Root $rootKey -SubKey $sub -Kind ([Microsoft.Win32.RegistryValueKind]::ExpandString) -Value '%SystemRoot%\System32'
            $state = Get-PathState -Root $rootKey -SubKey $sub
            $state.Kind | Should -Be ([Microsoft.Win32.RegistryValueKind]::ExpandString)
            $state.Value | Should -Be '%SystemRoot%\System32'
        }
        finally {
            $rootKey.DeleteSubKeyTree($sub, $false)
        }
    }

    It 'refuses to write a PATH above the environment limit' {
        $rootKey = [Microsoft.Win32.Registry]::CurrentUser
        $sub = 'Software\WindowsRescuePathLimit_' + [guid]::NewGuid()
        $previous = $script:PathLimit
        $script:PathLimit = 5
        try {
            { Set-PathState -Root $rootKey -SubKey $sub -Kind ([Microsoft.Win32.RegistryValueKind]::String) -Value 'C:\Windows' } |
                Should -Throw '*character*'
        }
        finally {
            $script:PathLimit = $previous
            $rootKey.DeleteSubKeyTree($sub, $false)
        }
    }

    It 'writes a cleaned user PATH and refuses to blank it' {
        $rootKey = [Microsoft.Win32.Registry]::CurrentUser
        $sub = 'Software\WindowsRescuePathRepair_' + [guid]::NewGuid()
        $log = Join-Path $TestDrive 'path.log'
        $script:RescueLog = $log
        try {
            Set-PathState -Root $rootKey -SubKey $sub -Kind ([Microsoft.Win32.RegistryValueKind]::String) -Value 'C:\Windows;C:\Windows'
            $changed = Repair-OnePath -Name 'User' -Root $rootKey -SubKey $sub
            $changed | Should -BeTrue
            (Get-PathState -Root $rootKey -SubKey $sub).Value | Should -Be 'C:\Windows'
            Set-PathState -Root $rootKey -SubKey $sub -Kind ([Microsoft.Win32.RegistryValueKind]::String) -Value ';;'
            { Repair-OnePath -Name 'User' -Root $rootKey -SubKey $sub } | Should -Throw '*would be empty*'
        }
        finally {
            $script:RescueLog = $null
            $rootKey.DeleteSubKeyTree($sub, $false)
        }
    }
}

Describe 'Drive repair decisions' {
    BeforeAll {
        . (Get-RescueScriptPath -Name 'repair_drive.ps1')
    }

    It 'scans NTFS online for a quick check and does not reboot' {
        $plan = Get-DriveRepairPlan -FileSystem 'NTFS' -Level 'quick'
        $plan.Arguments -join ' ' | Should -Be '/scan'
        $plan.PromptReboot | Should -BeFalse
        $follow = Get-DriveRepairPlan -FileSystem 'NTFS' -Level 'quick' -ScanExit 3
        $follow.Action | Should -Be 'done'
        $follow.PromptReboot | Should -BeFalse
    }

    It 'never infers spot-fix authorization from a numeric scan exit code' {
        $clean = Get-DriveRepairPlan -FileSystem 'NTFS' -Level 'mid' -ScanExit 0
        $clean.Action | Should -Be 'done'
        $alsoClean = Get-DriveRepairPlan -FileSystem 'ntfs' -Level 'mid' -ScanExit 1
        $alsoClean.Action | Should -Be 'done'
        $dirty = Get-DriveRepairPlan -FileSystem 'NTFS' -Level 'mid' -ScanExit 3
        $dirty.Action | Should -Be 'done'
        $dirty.Arguments.Count | Should -Be 0
        $dirty.PromptReboot | Should -BeFalse
    }

    It 'uses a surface scan for NTFS max and a bad-cluster scan only when asked' {
        $surface = Get-DriveRepairPlan -FileSystem 'NTFS' -Level 'max'
        $surface.Arguments -join ' ' | Should -Be '/r /x'
        $bad = Get-DriveRepairPlan -FileSystem 'NTFS' -Level 'max' -BadClusters $true
        $bad.Arguments -join ' ' | Should -Be '/b /x'
        $after = Get-DriveRepairPlan -FileSystem 'NTFS' -Level 'max' -ScanExit 3
        $after.Action | Should -Be 'done'
    }

    It 'keeps FAT checks read-only on quick and offline on mid and max' {
        $quick = Get-DriveRepairPlan -FileSystem 'FAT32' -Level 'quick'
        $quick.PromptReboot | Should -BeFalse
        $quick.Arguments.Count | Should -Be 0
        (Get-DriveRepairPlan -FileSystem 'FAT32' -Level 'mid').Arguments -join ' ' | Should -Be '/f /x'
        (Get-DriveRepairPlan -FileSystem 'exFAT' -Level 'max').Action | Should -Be 'unsupported'
        (Get-DriveRepairPlan -FileSystem 'FAT' -Level 'max').Arguments -join ' ' | Should -Be '/r /x'
    }

    It 'does not schedule chkdsk for an unsupported file system' {
        (Get-DriveRepairPlan -FileSystem 'ReFS' -Level 'max').Action | Should -Be 'unsupported'
    }

    It 'does not contain an immediate one-second reboot' {
        $cmd = Get-Content -LiteralPath (Join-Path $script:Root 'repair_drive.cmd') -Raw
        $scriptText = Get-Content -LiteralPath (Get-RescueScriptPath -Name 'repair_drive.ps1') -Raw
        $cmd | Should -Not -Match 'shutdown /r /t 1'
        $scriptText | Should -Not -Match 'shutdown /r /t 1'
    }
}

Describe 'optimize_windows arguments' {
    BeforeAll {
        $null = Import-RescueScriptFunction (Get-RescueScriptPath optimize_windows.ps1) RescueOptimize
    }

    AfterAll {
        Remove-Module -Name RescueOptimize -Force -ErrorAction SilentlyContinue
    }

    It 'parses /all without applying tweaks' {
        $opt = & (Get-Module RescueOptimize) { ConvertFrom-ArgumentString -Text '/all /dryrun' }
        $opt['Mouse'] | Should -BeTrue
        $opt['Cpu'] | Should -BeTrue
        $opt['SysMain'] | Should -BeTrue
        $opt['Tdr'] | Should -BeTrue
        $opt['DryRun'] | Should -BeTrue
        $opt['Undo'] | Should -BeFalse
    }

    It 'parses undo, help, and an unknown token' {
        $opt = & (Get-Module RescueOptimize) { ConvertFrom-ArgumentString -Text '/undo /help leftover' }
        $opt['Undo'] | Should -BeTrue
        $opt['Help'] | Should -BeTrue
        $opt['Unknown'] | Should -Contain 'leftover'
        $empty = & (Get-Module RescueOptimize) { ConvertFrom-ArgumentString -Text '' }
        $empty['Undo'] | Should -BeFalse
        $empty['Mouse'] | Should -BeFalse
    }

    It 'round-trips a baseline and ignores a duplicate key' {
        $file = Join-Path $TestDrive 'baseline.json'
        Set-RescueScriptVariable -ModuleName RescueOptimize -VariableName BaselineFile -Value $file
        Set-RescueScriptVariable -ModuleName RescueOptimize -VariableName Baseline -Value (New-Object System.Collections.Generic.List[object])
        & (Get-Module RescueOptimize) {
            $entry = @{ Key = 'Reg|LocalMachine|fixture|one'; Type = 'Registry'; Hive = 'LocalMachine'
                SubKey = 'fixture'; Name = 'one'; Existed = $true; Kind = 'DWord'; Value = 1 }
            Add-Baseline -Entry $entry
            $entry.Value = 9
            Add-Baseline -Entry $entry
        }
        Set-RescueScriptVariable -ModuleName RescueOptimize -VariableName Baseline -Value (New-Object System.Collections.Generic.List[object])
        $count = & (Get-Module RescueOptimize) { Import-Baseline; $script:Baseline.Count }
        $count | Should -Be 1
        $key = & (Get-Module RescueOptimize) { [string]$script:Baseline[0].Key }
        $key | Should -Be 'Reg|LocalMachine|fixture|one'
        (& (Get-Module RescueOptimize) { $script:Baseline[0].Value }) | Should -Be 1
    }

    It 'converts DWORD values that do not fit in a signed 32-bit integer' {
        $negative = & (Get-Module RescueOptimize) { ConvertTo-DWordInt32 -Value 4294967295 }
        $negative | Should -Be -1
        $edge = & (Get-Module RescueOptimize) { ConvertTo-DWordInt32 -Value 2147483648 }
        $edge | Should -Be -2147483648
        { & (Get-Module RescueOptimize) { ConvertTo-DWordInt32 -Value 4294967296 } } | Should -Throw '*DWORD*'
    }

    It 'treats a portable chassis and a battery as a portable computer' {
        Set-RescueCommand -ModuleName RescueOptimize -CommandName Get-CimInstance -Body {
            param($ClassName)
            if ($ClassName -eq 'Win32_SystemEnclosure') {
                return [pscustomobject]@{ ChassisTypes = 9 }
            }
            return @()
        }
        (& (Get-Module RescueOptimize) { Test-PortableComputer }) | Should -BeTrue
        Set-RescueCommand -ModuleName RescueOptimize -CommandName Get-CimInstance -Body {
            param($ClassName)
            if ($ClassName -eq 'Win32_SystemEnclosure') {
                return [pscustomobject]@{ ChassisTypes = 3 }
            }
            return @()
        }
        (& (Get-Module RescueOptimize) { Test-PortableComputer }) | Should -BeFalse
        Set-RescueCommand -ModuleName RescueOptimize -CommandName Get-CimInstance -Body {
            param($ClassName)
            if ($ClassName -eq 'Win32_SystemEnclosure') {
                return [pscustomobject]@{ ChassisTypes = @() }
            }
            return @([pscustomobject]@{ Name = 'BAT' })
        }
        (& (Get-Module RescueOptimize) { Test-PortableComputer }) | Should -BeTrue
    }

    It 'writes a log line when a log file is set' {
        $log = Join-Path $TestDrive 'optimize.log'
        Set-RescueScriptVariable -ModuleName RescueOptimize -VariableName LogFile -Value $log
        & (Get-Module RescueOptimize) { Write-Log -Level OK -Message 'baseline saved' }
        [System.IO.File]::ReadAllText($log) | Should -Match 'baseline saved'
    }
}

Describe 'System information and Wi-Fi helpers' {
    BeforeAll {
        . (Join-Path $script:Root 'powershell\get_system_info.ps1')
        . (Join-Path $script:Root 'powershell\WiFiPasswords.ps1')
    }

    It 'names DDR4 and DDR5 from the SMBIOS memory type' {
        Get-MemoryTypeName -SmbiosType 26 | Should -Be 'DDR4'
        Get-MemoryTypeName -SmbiosType 34 | Should -Be 'DDR5'
        Get-MemoryTypeName -SmbiosType 24 | Should -Be 'DDR3'
        Get-MemoryTypeName -SmbiosType 0 | Should -Be 'Unknown'
        Get-MemoryTypeName -SmbiosType 99 | Should -Be 'SMBIOS type 99'
    }

    It 'explains adapter RAM and rejects an empty value' {
        Get-AdapterRamNote -Bytes $null | Should -Be 'Not available'
        Get-AdapterRamNote -Bytes 0 | Should -Be 'Not available'
        Get-AdapterRamNote -Bytes 1GB | Should -Match '1 GB'
    }

    It 'appends report lines' {
        $script:Report = New-Object System.Collections.Generic.List[string]
        Add-Line 'CPU: test'
        $script:Report[0] | Should -Be 'CPU: test'
    }

    It 'reads a Wi-Fi key from profile XML and treats a missing key as open' {
        $xml = '<WLANProfile><MSM><security><sharedKey><keyMaterial>secret-value</keyMaterial></sharedKey></security></MSM></WLANProfile>'
        Get-WifiKeyFromProfileXml -Xml $xml | Should -Be 'secret-value'
        $open = '<WLANProfile><MSM><security><authEncryption><authentication>open</authentication></authEncryption></security></MSM></WLANProfile>'
        Get-WifiKeyFromProfileXml -Xml $open | Should -BeNullOrEmpty
        Get-WifiKeyFromProfileXml -Xml '' | Should -BeNullOrEmpty
        Get-WifiKeyFromProfileXml -Xml '<WLANProfile><keyMaterial></keyMaterial></WLANProfile>' | Should -BeNullOrEmpty
    }
}

Describe 'Volume scan decisions' {
    BeforeAll {
        . (Join-Path $script:Root 'powershell\repair_volumes.ps1')
    }

    It 'classifies scan text' {
        Test-ScanNeedsFix -Result '' | Should -Be 'empty'
        Test-ScanNeedsFix -Result 'NoErrorsFound' | Should -Be 'clean'
        Test-ScanNeedsFix -Result 'ScanErrorsFoundNeedSpotFix' | Should -Be 'repair'
        Test-ScanNeedsFix -Result 'ScanAndFixRequired' | Should -Be 'unknown'
        Test-ScanNeedsFix -Result 'ErrorsFound on the volume' | Should -Be 'unknown'
        Test-ScanNeedsFix -Result 'something else' | Should -Be 'unknown'
    }
}

Describe 'Windows Update reset' {
    BeforeAll {
        Import-RescueScriptFunction -Path (Get-RescueScriptPath -Name 'reset_windows_update.ps1') -Name RescueReset
    }

    AfterAll {
        Remove-Module -Name RescueReset -Force -ErrorAction SilentlyContinue
    }

    It 'renames a download folder and restores it' {
        $folder = Join-Path $TestDrive 'SoftwareDistribution'
        New-Item -ItemType Directory -Path $folder | Out-Null
        $log = Join-Path $TestDrive 'reset.log'
        Set-RescueScriptVariable -ModuleName RescueReset -VariableName RescueLog -Value $log
        Set-RescueCommand -ModuleName RescueReset -CommandName Get-Date -Body { param($Format) $null = $Format; '20200101_010101' }
        $renamed = & (Get-Module RescueReset) { param($Path) Rename-UpdateFolder -Path $Path } $folder
        Test-Path -LiteralPath $folder | Should -BeFalse
        Test-Path -LiteralPath $renamed | Should -BeTrue
        $renamed | Should -Be ($folder + '.old_20200101_010101')
        & (Get-Module RescueReset) { param($Backup, $Original) Restore-UpdateFolder -Backup $Backup -Original $Original } $renamed $folder
        Test-Path -LiteralPath $folder | Should -BeTrue
        Test-Path -LiteralPath $renamed | Should -BeFalse
    }

    It 'leaves an existing folder alone and ignores a missing backup' {
        $folder = Join-Path $TestDrive 'catroot2'
        $backup = Join-Path $TestDrive 'catroot2.old_20200101_010101'
        New-Item -ItemType Directory -Path $folder | Out-Null
        New-Item -ItemType Directory -Path $backup | Out-Null
        & (Get-Module RescueReset) { param($Backup, $Original) Restore-UpdateFolder -Backup $Backup -Original $Original } $backup $folder
        Test-Path -LiteralPath $backup | Should -BeTrue
        { & (Get-Module RescueReset) { Restore-UpdateFolder -Backup $null -Original 'C:\missing' } } | Should -Not -Throw
        $missing = & (Get-Module RescueReset) { param($Path) Rename-UpdateFolder -Path $Path } (Join-Path $TestDrive 'absent-folder')
        $missing | Should -BeNullOrEmpty
    }

    It 'does not stop a service that is already stopped or missing' {
        $log = Join-Path $TestDrive 'services.log'
        Set-RescueScriptVariable -ModuleName RescueReset -VariableName RescueLog -Value $log
        Set-RescueCommand -ModuleName RescueReset -CommandName Get-Service -Body { $null }
        & (Get-Module RescueReset) { Stop-IfRunning -Name 'WindowsRescueMissingService' }
        [System.IO.File]::ReadAllText($log) | Should -Match 'not installed'
        $stopped = [pscustomobject]@{ Status = 'Stopped' }
        Set-RescueCommand -ModuleName RescueReset -CommandName Get-Service -Body { $stopped }
        Set-RescueCommand -ModuleName RescueReset -CommandName Stop-Service -Body { throw 'should not stop' }
        { & (Get-Module RescueReset) { Stop-IfRunning -Name 'bits' } } | Should -Not -Throw
    }

    It 'stops a running service and reports a service that stays running' {
        $running = [pscustomobject]@{ Status = 'Running' }
        $running | Add-Member -MemberType ScriptMethod -Name Refresh -Value { $this.Status = 'Stopped' }
        Set-RescueCommand -ModuleName RescueReset -CommandName Get-Service -Body { $running }
        Set-RescueCommand -ModuleName RescueReset -CommandName Stop-Service -Body { }
        { & (Get-Module RescueReset) { Stop-IfRunning -Name 'bits' } } | Should -Not -Throw
        $stuck = [pscustomobject]@{ Status = 'Running' }
        $stuck | Add-Member -MemberType ScriptMethod -Name Refresh -Value { }
        Set-RescueCommand -ModuleName RescueReset -CommandName Get-Service -Body { $stuck }
        { & (Get-Module RescueReset) { Stop-IfRunning -Name 'bits' } } | Should -Throw '*did not stop*'
    }

    It 'verifies a service restart and reports failures' {
        $calls = @{ N = 0 }
        Set-RescueCommand -ModuleName RescueReset -CommandName Get-Service -Body {
            $calls.N++
            if ($calls.N -eq 1) { return [pscustomobject]@{ Status = 'Stopped'; StartType = 'Manual' } }
            return [pscustomobject]@{ Status = 'Running'; StartType = 'Manual' }
        }.GetNewClosure()
        Set-RescueCommand -ModuleName RescueReset -CommandName Start-Service -Body { }
        $started = & (Get-Module RescueReset) { Start-IfAllowed -Name 'bits' }
        $started | Should -BeTrue
        Set-RescueCommand -ModuleName RescueReset -CommandName Get-Service -Body {
            [pscustomobject]@{ Status = 'Stopped'; StartType = 'Disabled' }
        }
        $disabled = & (Get-Module RescueReset) { Start-IfAllowed -Name 'bits' }
        $disabled | Should -BeFalse
        Set-RescueCommand -ModuleName RescueReset -CommandName Get-Service -Body {
            [pscustomobject]@{ Status = 'Stopped'; StartType = 'Manual' }
        }
        Set-RescueCommand -ModuleName RescueReset -CommandName Start-Service -Body { throw 'denied' }
        $failed = & (Get-Module RescueReset) { Start-IfAllowed -Name 'bits' }
        $failed | Should -BeFalse
    }
}

Describe 'Free space temp deletion' {
    BeforeAll {
        Import-RescueScriptFunction -Path (Get-RescueScriptPath -Name 'free_space_cleanup.ps1') -Name RescueFreeSpace
    }

    AfterAll {
        Remove-Module -Name RescueFreeSpace -Force -ErrorAction SilentlyContinue
    }

    It 'deletes files inside a temp folder and keeps the folder' {
        $folder = Join-Path $TestDrive 'Temp'
        New-Item -ItemType Directory -Path $folder | Out-Null
        Set-Content -LiteralPath (Join-Path $folder 'old.txt') -Value 'gone'
        $log = Join-Path $TestDrive 'free.log'
        Set-RescueScriptVariable -ModuleName RescueFreeSpace -VariableName RescueLog -Value $log
        & (Get-Module RescueFreeSpace) { param($Path) Remove-TempContent -Path $Path } $folder
        Test-Path -LiteralPath $folder | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $folder 'old.txt') | Should -BeFalse
        [System.IO.File]::ReadAllText($log) | Should -Match '0 item'
    }

    It 'reports a temp folder that is not there' {
        $log = Join-Path $TestDrive 'free-missing.log'
        Set-RescueScriptVariable -ModuleName RescueFreeSpace -VariableName RescueLog -Value $log
        & (Get-Module RescueFreeSpace) { param($Path) Remove-TempContent -Path $Path } (Join-Path $TestDrive 'no-such-temp')
        [System.IO.File]::ReadAllText($log) | Should -Match 'not present'
    }

    It 'keeps a file that cannot be deleted' {
        $folder = Join-Path $TestDrive 'Locked'
        New-Item -ItemType Directory -Path $folder | Out-Null
        $locked = Join-Path $folder 'busy.txt'
        Set-Content -LiteralPath $locked -Value 'busy'
        $stream = [System.IO.File]::Open($locked, 'Open', 'Read', 'None')
        try {
            & (Get-Module RescueFreeSpace) { param($Path) Remove-TempContent -Path $Path } $folder
        }
        finally {
            $stream.Dispose()
        }
        Test-Path -LiteralPath $locked | Should -BeTrue
        Test-Path -LiteralPath $folder | Should -BeTrue
    }
}

Describe 'Certificate repair arguments' {
    It 'calls certutil with the trust-list and private-key repair verbs' {
        $text = [System.IO.File]::ReadAllText((Get-RescueScriptPath -Name 'repair_certificates.ps1'))
        foreach ($token in @('-syncWithWU', '-generateSSTFromWU', '-verifyCTL', 'AuthRootWU', 'DisallowedWU', '-repairstore')) {
            $text.Contains($token) | Should -BeTrue -Because "the certificate script should contain $token"
        }
        $text | Should -Not -Match '(?im)^\s*Invoke-Certutil[^\r\n]*-(?:urlcache|PolicyCache)'
    }
}

Describe 'Drive optimization' {
    BeforeAll {
        Import-RescueScriptFunction -Path (Get-RescueScriptPath -Name 'optimize_drives.ps1') -Name RescueDrives
    }

    AfterAll {
        Remove-Module -Name RescueDrives -Force -ErrorAction SilentlyContinue
    }

    It 'returns the exit code from defrag and does not launch it' {
        $seen = @{ Arguments = $null }
        Set-RescueCommand -ModuleName RescueDrives -CommandName Start-Process -Body {
            param($FilePath, $ArgumentList, [switch]$Wait, [switch]$PassThru, [switch]$NoNewWindow)
            $null = $FilePath, $Wait, $PassThru, $NoNewWindow
            $seen.Arguments = @($ArgumentList)
            [pscustomobject]@{ ExitCode = 4 }
        }.GetNewClosure()
        $code = & (Get-Module RescueDrives) { Invoke-Defrag -Arguments @('T:', '/O', '/H') }
        $code | Should -Be 4
        $seen.Arguments -join ' ' | Should -Be 'T: /O /H'
    }

    It 'reports an unknown media type when no physical disk is returned' {
        Set-RescueCommand -ModuleName RescueDrives -CommandName Get-Partition -Body { }
        $media = & (Get-Module RescueDrives) { Get-SystemMediaType }
        $media | Should -Be 'Unknown'
    }

    It 'runs boot optimization only for a hard disk' {
        $text = [System.IO.File]::ReadAllText((Get-RescueScriptPath -Name 'optimize_drives.ps1'))
        $text | Should -Match 'Invoke-Defrag -Arguments @\(\$target, ''/O'', ''/H''\)'
        $text | Should -Not -Match "Invoke-Defrag[^\r\n]*'/C'"
        $text | Should -Match '\$media -eq ''HDD'''
        $text | Should -Match "'/B'"
    }
}

Describe 'Network native commands' {
    BeforeAll {
        Import-RescueScriptFunction -Path (Get-RescueScriptPath -Name 'repair_network_issues.ps1') -Name RescueNetwork
    }

    AfterAll {
        Remove-Module -Name RescueNetwork -Force -ErrorAction SilentlyContinue
    }

    It 'returns the exit code and output of a harmless command' {
        $definition = (Get-Command -Module RescueNetwork -Name Invoke-Native).Definition
        $probe = 'function Invoke-Native {' + $definition + '}' + @'

$r = Invoke-Native -FilePath (Join-Path ([Environment]::SystemDirectory) 'cmd.exe') -ArgumentList @('/d','/c','echo rescue-net & exit 4')
$r | ConvertTo-Json | Set-Content -LiteralPath 'native.json'
'@
        $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($probe))
        $ps = Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
        Invoke-RescueTestProcess $ps "-NoLogo -NoProfile -NonInteractive -EncodedCommand $encoded" $TestDrive | Should -Be 0
        $result = Get-Content -Raw -LiteralPath (Join-Path $TestDrive 'native.json') | ConvertFrom-Json
        $result.ExitCode | Should -Be 4
        $result.Output | Should -Match 'rescue-net'
    }
}

Describe 'Security and account logs' {
    BeforeAll {
        Import-RescueScriptFunction -Path (Get-RescueScriptPath -Name 'repair_security_issues.ps1') -Name RescueSecurity
        Import-RescueScriptFunction -Path (Get-RescueScriptPath -Name 'repair_user_account_issues.ps1') -Name RescueAccounts
    }

    AfterAll {
        Remove-Module -Name RescueSecurity, RescueAccounts -Force -ErrorAction SilentlyContinue
    }

    It 'writes a security log line without changing firewall or Defender settings' {
        $log = Join-Path $TestDrive 'security.log'
        Set-RescueScriptVariable -ModuleName RescueSecurity -VariableName RescueLog -Value $log
        & (Get-Module RescueSecurity) { Write-RescueLog -Level 'INFO' -Message 'reported only' }
        [System.IO.File]::ReadAllText($log) | Should -Match 'reported only'
    }

    It 'writes an account log line without deleting a profile' {
        $log = Join-Path $TestDrive 'account.log'
        Set-RescueScriptVariable -ModuleName RescueAccounts -VariableName RescueLog -Value $log
        & (Get-Module RescueAccounts) { Write-RescueLog -Level 'OK' -Message 'profile kept' }
        [System.IO.File]::ReadAllText($log) | Should -Match 'profile kept'
    }
}

Describe 'Windows Update helpers' {
    BeforeAll {
        Import-RescueScriptFunction -Path (Get-RescueScriptPath -Name 'update_windows.ps1') -Name RescueWindowsUpdate
    }

    AfterAll {
        Remove-Module -Name RescueWindowsUpdate -Force -ErrorAction SilentlyContinue
    }

    It 'finishes a zero-second countdown without sleeping' {
        $watch = [System.Diagnostics.Stopwatch]::StartNew()
        $restart = & (Get-Module RescueWindowsUpdate) { Show-RestartCountdown -Seconds 0 }
        $watch.Stop()
        $restart | Should -BeFalse
        $watch.Elapsed.TotalSeconds | Should -BeLessThan 3
    }

    It 'imports PSWindowsUpdate when it is already installed' {
        $env:RESCUE_IMPORTED = '0'
        Set-RescueCommand -ModuleName RescueWindowsUpdate -CommandName Get-Module -Body { [pscustomobject]@{ Name = 'PSWindowsUpdate' } }
        Set-RescueCommand -ModuleName RescueWindowsUpdate -CommandName Import-Module -Body { $env:RESCUE_IMPORTED = '1' }
        Set-RescueCommand -ModuleName RescueWindowsUpdate -CommandName Install-Module -Body { throw 'should not install' }
        Set-RescueCommand RescueWindowsUpdate Install-PackageProvider { throw 'should not install' }
        & (Get-Module RescueWindowsUpdate) { Install-WindowsUpdateModule }
        $env:RESCUE_IMPORTED | Should -Be '1'
    }

    It 'installs from PSGallery without changing its trust policy' {
        $calls = [Collections.Generic.List[string]]::new()
        Set-RescueCommand -ModuleName RescueWindowsUpdate -CommandName Get-Module -Body { $null }
        Set-RescueCommand RescueWindowsUpdate Install-PackageProvider { param($Name) $calls.Add($Name) }.GetNewClosure()
        Set-RescueCommand RescueWindowsUpdate Set-PSRepository { throw 'Trust policy must not change.' }
        Set-RescueCommand RescueWindowsUpdate Install-Module { param($Name, $Repository) $calls.Add("$Repository/$Name") }.GetNewClosure()
        Set-RescueCommand RescueWindowsUpdate Import-Module { param($Name) $calls.Add($Name) }.GetNewClosure()
        & (Get-Module RescueWindowsUpdate) { Install-WindowsUpdateModule }
        $calls -join ',' | Should -Be 'NuGet,PSGallery/PSWindowsUpdate,PSWindowsUpdate'
    }
}

Describe 'Store helpers' {
    BeforeAll {
        Import-RescueScriptFunction -Path (Get-RescueScriptPath -Name 'update_windows_store.ps1') -Name RescueStore
    }

    AfterAll {
        Remove-Module -Name RescueStore -Force -ErrorAction SilentlyContinue
    }

    It 'does not update or repair when WhatIf is set' {
        Set-RescueCommand -ModuleName RescueStore -CommandName Update-StoreAppViaWinRT -Body { throw 'WinRT should not run' }
        Set-RescueCommand -ModuleName RescueStore -CommandName Update-StoreAppViaWinGet -Body { throw 'WinGet should not run' }
        Set-RescueCommand -ModuleName RescueStore -CommandName Update-StoreAppLegacy -Body { throw 'legacy should not run' }
        Set-RescueCommand -ModuleName RescueStore -CommandName Add-AppxPackage -Body { throw 'registration should not run' }
        Set-RescueCommand RescueStore Start-Process { throw 'wsreset should not run' }
        Set-RescueCommand RescueStore Get-AppxPackage { throw 'package query should not run' }
        $updated = & (Get-Module RescueStore) { Update-StoreApp -WhatIf }
        $repaired = & (Get-Module RescueStore) { Repair-WindowsStore -WhatIf }
        $updated | Should -BeFalse
        $repaired | Should -BeFalse
    }

    It 'stops before an update method when the Store package is missing' {
        Set-RescueCommand -ModuleName RescueStore -CommandName Get-AppxPackage -Body { $null }
        Set-RescueCommand -ModuleName RescueStore -CommandName Update-StoreAppViaWinRT -Body { throw 'WinRT should not run' }
        $updated = & (Get-Module RescueStore) { Update-StoreApp -Confirm:$false }
        $updated | Should -BeFalse
    }

    It 'recommends repair for a missing package or multiple minor issues, not a healthy Store' {
        Set-RescueCommand -ModuleName RescueStore -CommandName Get-AppxPackage -Body { $null }
        Set-RescueCommand -ModuleName RescueStore -CommandName Test-Path -Body { $true }
        Set-RescueCommand -ModuleName RescueStore -CommandName Get-Service -Body {
            [pscustomobject]@{ Status = 'Running'; StartType = 'Manual' }
        }
        $broken = & (Get-Module RescueStore) { Test-WindowsStoreHealth }
        $broken | Should -BeTrue
        Set-RescueCommand -ModuleName RescueStore -CommandName Get-AppxPackage -Body {
            [pscustomobject]@{ Status = 'Ok'; Version = '1.2.3'; InstallLocation = 'C:\Store' }
        }
        $healthy = & (Get-Module RescueStore) { Test-WindowsStoreHealth }
        $healthy | Should -BeFalse
        Set-RescueCommand RescueStore Test-Path { $false }
        (& (Get-Module RescueStore) { Test-WindowsStoreHealth }) | Should -BeTrue
    }
}

Describe 'Print queue helpers' {
    BeforeAll {
        Import-RescueScriptFunction -Path (Join-Path $script:Root 'powershell\print_queue_viewer.ps1') -Name RescuePrint
    }

    AfterAll {
        Remove-Module -Name RescuePrint -Force -ErrorAction SilentlyContinue
    }

    It 'loads the menu commands and does not wait when input is redirected' {
        Get-Command -Module RescuePrint -Name Show-PrinterMenu | Should -Not -BeNullOrEmpty
        Get-Command -Module RescuePrint -Name Show-PrintQueue | Should -Not -BeNullOrEmpty
        if ([Console]::IsInputRedirected) {
            { & (Get-Module RescuePrint) { Wait-ForUserKey } } | Should -Not -Throw
        }
        else {
            $text = [System.IO.File]::ReadAllText((Join-Path $script:Root 'powershell\print_queue_viewer.ps1'))
            $text | Should -Match 'IsInputRedirected'
        }
    }
}

Describe 'Inline command behavior' {
    It 'propagates <Expected> from a quoted non-elevated fixture or canceled launch' -ForEach @(
        @{ Cancel = 'no'; Expected = 3010; Options = '/includedrivers' }
        @{ Cancel = 'no'; Expected = 3010; Options = '' }
        @{ Cancel = 'yes'; Expected = 1223; Options = '/includedrivers' }
    ) {
        $fixture = Join-Path $TestDrive 'probe & argument check.cmd'
        $record = Join-Path $TestDrive ('trace ' + [guid]::NewGuid())
        [IO.File]::WriteAllLines($fixture, @('@echo off', 'if not "%~2"=="" exit /b 91', '> "%TRACE_FILE%" echo([%~1]', 'exit /b 3010'))
        # Exercise cmd.exe's actual quoting and exit codes, never the RunAs verb.
        $stub = @'
function Start-Process {
    param($FilePath,$Verb,$ArgumentList,[switch]$Wait,[switch]$PassThru)
    if ($FilePath -ne (Join-Path ([Environment]::SystemDirectory) 'cmd.exe')) { throw 'Unexpected executable.' }
    if ($Verb -ne 'RunAs' -or -not $Wait -or -not $PassThru) { throw 'Unexpected launch contract.' }
    if ($env:CANCEL_LAUNCH -eq 'yes') { throw [ComponentModel.Win32Exception]::new(1223) }
    $info = [Diagnostics.ProcessStartInfo]::new($FilePath, $ArgumentList)
    $info.UseShellExecute = $false
    $child = [Diagnostics.Process]::Start($info)
    try {
        if (-not $child.WaitForExit(5000)) { $child.Kill(); throw 'Fixture did not exit.' }
        @{ExitCode = $child.ExitCode}
    } finally { $child.Dispose() }
}
'@
        $body = $stub + "`r`n" + [IO.File]::ReadAllText((Join-Path $script:Root 'ps\Request-ProcessElevation.ps1'))
        $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($body))
        $environment = @{ SCRIPT_PATH = $fixture; SCRIPT_ARGS = $Options; TRACE_FILE = $record; CANCEL_LAUNCH = $Cancel }
        $powershell = Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
        Invoke-RescueTestProcess $powershell "-NoLogo -NoProfile -NonInteractive -EncodedCommand $encoded" $TestDrive $environment | Should -Be $Expected
        if ($Cancel -eq 'yes') { [IO.File]::Exists($record) | Should -BeFalse }
        else { [IO.File]::ReadAllText($record).TrimEnd() | Should -BeExactly "[$Options]" }
    }

    It 'prints both timestamp formats' {
        $compact = Invoke-RescueInline -Path (Join-Path $script:Root 'ps\Get-RescueStamp_yyyyMMdd-HHmmss.ps1')
        $underscored = Invoke-RescueInline -Path (Join-Path $script:Root 'ps\Get-RescueStamp_yyyyMMdd_HHmmss.ps1')
        $dateTime = Invoke-RescueInline -Path (Join-Path $script:Root 'ps\Get-RescueStampDateTime_yyyyMMdd_HHmmss.ps1')
        $compact | Should -Match '^\d{8}-\d{6}$'
        $underscored | Should -Match '^\d{8}_\d{6}$'
        $dateTime | Should -Match '^\d{8}_\d{6}$'
    }

    It 'returns 2 only when the computer is domain joined' {
        $joined = Invoke-RescueInline -Path (Join-Path $script:Root 'ps\Test-ComputerDomainJoined.ps1') -Prelude {
            function Get-CimInstance { [pscustomobject]@{ PartOfDomain = $true } }
        }
        $workgroup = Invoke-RescueInline -Path (Join-Path $script:Root 'ps\Test-ComputerDomainJoined.ps1') -Prelude {
            function Get-CimInstance { [pscustomobject]@{ PartOfDomain = $false } }
        }
        $joined | Should -Be 2
        $workgroup | Should -Be 0
    }

    It 'returns 2 only when a battery is present' {
        $laptop = Invoke-RescueInline -Path (Join-Path $script:Root 'ps\Test-ComputerBattery.ps1') -Prelude {
            function Get-CimInstance { [pscustomobject]@{ Name = 'Battery' } }
        }
        $desktop = Invoke-RescueInline -Path (Join-Path $script:Root 'ps\Test-ComputerBattery.ps1') -Prelude {
            function Get-CimInstance { $null }
        }
        $laptop | Should -Be 2
        $desktop | Should -Be 0
    }

    It 'tees winget output and returns its exit code' {
        $log = Join-Path $TestDrive 'winget.log'
        $env:WINGET_LOG = $log
        $code = Invoke-RescueInline -Path (Join-Path $script:Root 'ps\Invoke-WingetUpgradeAll.ps1') -Prelude {
            function winget.exe {
                'package upgraded'
                $global:LASTEXITCODE = 9
            }
        }
        $code | Should -Be 9
        [System.IO.File]::ReadAllText($log) | Should -Match 'package upgraded'
    }

    It 'speaks the internal environment transport value' {
        if (-not ('RescueSpeechProbe' -as [type])) {
            Add-Type -TypeDefinition @'
public class RescueSpeechProbe {
    public static string Spoken;
    public void Speak(string text) { RescueSpeechProbe.Spoken = text ?? ""; }
}
'@
        }
        [RescueSpeechProbe]::Spoken = $null
        $env:TTS_MESSAGE = 'rescue-speech-test'
        $source = [System.IO.File]::ReadAllText((Join-Path $script:Root 'ps\Invoke-SpeechMessage.ps1'))
        $source = $source.Replace('Add-Type -AssemblyName System.Speech; ', '')
        $source = $source.Replace('System.Speech.Synthesis.SpeechSynthesizer', 'RescueSpeechProbe')
        & ([scriptblock]::Create($source))
        [RescueSpeechProbe]::Spoken | Should -Be 'rescue-speech-test'
    }
}

Describe 'Hardening command behavior' {
    BeforeAll {
        $null = Import-RescueScriptFunction (Get-RescueScriptPath harden_windows.ps1) RescueHarden
    }
    AfterAll {
        Remove-Module -Name RescueHarden -Force -ErrorAction SilentlyContinue
    }

    It 'records Defender, SMB, feature, and account state' {
        $backup = Join-Path $TestDrive 'backup'
        New-Item -ItemType Directory -Path $backup | Out-Null
        $env:BACKUP_DIR = $backup
        Set-RescueCommand RescueHarden Get-MpPreference { [pscustomobject]@{ DisableRealtimeMonitoring = $false } }
        Set-RescueCommand RescueHarden Get-SmbServerConfiguration { [pscustomobject]@{ EnableSMB1Protocol = $false } }
        Set-RescueCommand RescueHarden Get-WindowsOptionalFeature { [pscustomobject]@{ FeatureName = 'SMB1Protocol'; State = 'Disabled' } }
        Set-RescueCommand RescueHarden Get-LocalUser { [pscustomobject]@{ Name = 'Guest'; Enabled = $false; SID = 'S-1-5-21-501' } }
        $code = & (Get-Module RescueHarden) { Save-HardenPowerShellState }
        $code | Should -Be 0
        $saved = [System.IO.File]::ReadAllText((Join-Path $backup 'prior_state_powershell.txt'))
        $saved | Should -Match 'Get-MpPreference'
        $saved | Should -Match 'Get-SmbServerConfiguration'
        $saved | Should -Match 'SMB1Protocol'
        $saved | Should -Match 'Local users'
    }

    It 'records an unavailable Defender preference without marking it backed up' {
        $backup = Join-Path $TestDrive 'backup-unavailable'
        New-Item -ItemType Directory -Path $backup | Out-Null
        $env:BACKUP_DIR = $backup
        Set-RescueCommand RescueHarden Get-MpPreference { throw 'defender missing' }
        Set-RescueCommand RescueHarden Get-SmbServerConfiguration { throw 'smb missing' }
        Set-RescueCommand RescueHarden Get-WindowsOptionalFeature { throw 'feature missing' }
        Set-RescueCommand RescueHarden Get-LocalUser { throw 'users missing' }
        $code = & (Get-Module RescueHarden) { Save-HardenPowerShellState }
        $code | Should -Be 1
        Test-Path (Join-Path $backup 'Get-MpPreference.saved') | Should -BeFalse
        $saved = [System.IO.File]::ReadAllText((Join-Path $backup 'prior_state_powershell.txt'))
        $saved | Should -Match 'unavailable: defender missing'
    }

    It 'creates a restore point or reports that it was not created' {
        Set-RescueCommand RescueHarden Checkpoint-Computer { }
        $created = @(& (Get-Module RescueHarden) { New-HardenRestorePoint })
        $created[-1] | Should -Be 0
        ($created -join ' ') | Should -Match 'Restore point created'
        Set-RescueCommand RescueHarden Checkpoint-Computer { throw 'system restore is off' }
        $failed = @(& (Get-Module RescueHarden) { New-HardenRestorePoint })
        $failed[-1] | Should -Be 1
        Set-RescueCommand RescueHarden Checkpoint-Computer {
            [CmdletBinding()]
            param($Description, $RestorePointType)
            $null = $Description, $RestorePointType
            Write-Warning 'only one restore point is allowed every 24 hours'
        }
        $warned = @(& (Get-Module RescueHarden) { New-HardenRestorePoint })
        $warned[-1] | Should -Be 3
    }

    It 'skips Defender when the engine is off and verifies a normal configuration' {
        Set-RescueCommand RescueHarden Get-MpComputerStatus { [pscustomobject]@{ AMServiceEnabled = $false; AMRunningMode = 'Normal' } }
        Set-RescueCommand RescueHarden Set-MpPreference { throw 'should not change Defender' }
        $skipped = @(& (Get-Module RescueHarden) { Set-HardenDefender })
        $skipped[-1] | Should -Be 3
        Set-RescueCommand RescueHarden Get-MpComputerStatus { [pscustomobject]@{ AMServiceEnabled = $true; AMRunningMode = 'Passive' } }
        $passive = @(& (Get-Module RescueHarden) { Set-HardenDefender })
        $passive[-1] | Should -Be 3
        Set-RescueCommand RescueHarden Get-MpComputerStatus { [pscustomobject]@{ AMServiceEnabled = $true; AMRunningMode = 'Normal' } }
        Set-RescueCommand RescueHarden Set-MpPreference { }
        Set-RescueCommand RescueHarden Get-MpPreference {
            [pscustomobject]@{
                DisableRealtimeMonitoring = $false
                DisableBehaviorMonitoring = $false
                DisableIOAVProtection    = $false
                DisableScriptScanning    = $false
                EnableNetworkProtection  = 'Enabled'
                PUAProtection            = '1'
            }
        }
        $verified = @(& (Get-Module RescueHarden) { Set-HardenDefender })
        $verified[-1] | Should -Be 0
        Set-RescueCommand RescueHarden Get-MpPreference {
            [pscustomobject]@{
                DisableRealtimeMonitoring = $true
                DisableBehaviorMonitoring = $false
                DisableIOAVProtection    = $false
                DisableScriptScanning    = $false
                EnableNetworkProtection  = 'Enabled'
                PUAProtection            = 'Enabled'
            }
        }
        $blocked = @(& (Get-Module RescueHarden) { Set-HardenDefender })
        $blocked[-1] | Should -Be 2
    }

    It 'disables the SMB1 server only when the change sticks' {
        Set-RescueCommand RescueHarden Set-SmbServerConfiguration { }
        Set-RescueCommand RescueHarden Get-SmbServerConfiguration { [pscustomobject]@{ EnableSMB1Protocol = $false } }
        $done = & (Get-Module RescueHarden) { Disable-HardenSmb1Server }
        @($done)[-1] | Should -Be 0
        Set-RescueCommand RescueHarden Get-SmbServerConfiguration { [pscustomobject]@{ EnableSMB1Protocol = $true } }
        $stuck = & (Get-Module RescueHarden) { Disable-HardenSmb1Server }
        @($stuck)[-1] | Should -Be 2
        Set-RescueCommand RescueHarden Set-SmbServerConfiguration { throw 'access denied' }
        $broken = @(& (Get-Module RescueHarden) { Disable-HardenSmb1Server })
        $broken[-1] | Should -Be 1
    }

    It 'disables the SMB1 feature when it is enabled' {
        Set-RescueCommand RescueHarden Get-WindowsOptionalFeature { [pscustomobject]@{ State = 'Disabled' } }
        Set-RescueCommand RescueHarden Disable-WindowsOptionalFeature { throw 'should not disable' }
        $idle = @(& (Get-Module RescueHarden) { Disable-HardenSmb1Feature })
        $idle[-1] | Should -Be 0
        ($idle -join ' ') | Should -Match 'not enabled'
        Set-RescueCommand RescueHarden Get-WindowsOptionalFeature { [pscustomobject]@{ State = 'Enabled' } }
        Set-RescueCommand RescueHarden Disable-WindowsOptionalFeature { [pscustomobject]@{ RestartNeeded = $true } }
        $removed = @(& (Get-Module RescueHarden) { Disable-HardenSmb1Feature })
        $removed[-1] | Should -Be 0
        ($removed -join ' ') | Should -Match 'Restart required'
    }

    It 'disables the built-in Guest account when it is enabled' {
        Set-RescueCommand RescueHarden Get-LocalUser { @() }
        Set-RescueCommand RescueHarden Disable-LocalUser { throw 'should not disable' }
        $missing = @(& (Get-Module RescueHarden) { Disable-HardenGuest })
        $missing[-1] | Should -Be 0
        $env:RESCUE_GUEST_CALLED = '0'
        Set-RescueCommand RescueHarden Get-LocalUser { [pscustomobject]@{ Name = 'Guest'; Enabled = $false; SID = [pscustomobject]@{ Value = 'S-1-5-21-501' } } }
        Set-RescueCommand RescueHarden Disable-LocalUser { $env:RESCUE_GUEST_CALLED = '1' }
        $already = & (Get-Module RescueHarden) { Disable-HardenGuest }
        @($already)[-1] | Should -Be 0
        $env:RESCUE_GUEST_CALLED | Should -Be '0'
        Set-RescueCommand RescueHarden Get-LocalUser { [pscustomobject]@{ Name = 'Guest'; Enabled = $true; SID = [pscustomobject]@{ Value = 'S-1-5-21-501' } } }
        $turnedOff = & (Get-Module RescueHarden) { Disable-HardenGuest }
        @($turnedOff)[-1] | Should -Be 0
        $env:RESCUE_GUEST_CALLED | Should -Be '1'
    }

    It 'sets NetBIOS off and reports an adapter that rejects the change' {
        $env:RESCUE_NETBIOS = '0'
        Set-RescueCommand RescueHarden Get-ChildItem {
            $key = [pscustomobject]@{ PSChildName = 'Tcpip_{1}'; PSPath = 'HKLM:\stub' }
            $key | Add-Member ScriptMethod GetValue { 1 } -PassThru
        }
        Set-RescueCommand RescueHarden Set-ItemProperty { $env:RESCUE_NETBIOS = '1' }
        Set-RescueCommand RescueHarden Get-CimInstance { [pscustomobject]@{ Description = 'Ethernet' } }
        Set-RescueCommand RescueHarden Invoke-CimMethod { [pscustomobject]@{ ReturnValue = 0 } }
        $ok = & (Get-Module RescueHarden) { Disable-HardenNetBt }
        @($ok)[-1] | Should -Be 0
        $env:RESCUE_NETBIOS | Should -Be '1'
        Set-RescueCommand RescueHarden Get-ChildItem { @() }
        Set-RescueCommand RescueHarden Set-ItemProperty { }
        Set-RescueCommand RescueHarden Invoke-CimMethod { [pscustomobject]@{ ReturnValue = 5 } }
        $rejected = & (Get-Module RescueHarden) { Disable-HardenNetBt }
        @($rejected)[-1] | Should -Be 2
    }

    It 'unwraps mixed hardening step output before treating it as an exit code' {
        $code = @(
            & (Get-Module RescueHarden) {
                Convert-HardenStepOutput -Output @('Defender preferences verified', 0)
            }
        )[-1]
        $code | Should -Be 0
        $skip = @(
            & (Get-Module RescueHarden) {
                Convert-HardenStepOutput -Output @('Defender engine disabled or passive; skipping', 3)
            }
        )[-1]
        $skip | Should -Be 3
        $plain = @(
            & (Get-Module RescueHarden) {
                Convert-HardenStepOutput -Output 0
            }
        )[-1]
        $plain | Should -Be 0

        {
            & (Get-Module RescueHarden) {
                Write-HardenReport -Code @('Defender preferences verified', 0) -Success 'ok' -Failure 'fail'
            }
        } | Should -Throw

        $payload = [IO.File]::ReadAllText((Join-Path $script:Root 'powershell\harden_windows.ps1'))
        $payload | Should -Match 'Convert-HardenStepOutput -Output @\(Set-HardenDefender\)'
        $payload | Should -Match 'Convert-HardenStepOutput -Output @\(Disable-HardenGuest\)'
        $payload | Should -Match 'Convert-HardenStepOutput -Output @\(Disable-HardenSmb1Feature\)'
        $payload | Should -Not -Match '\$defender = Set-HardenDefender\s*$'
    }
}

Describe 'Safety guards' {
    It 'does not delete profiles, reset the stack, or delete tasks from the report scripts' {
        $files = @(
            'repair_user_account_issues.ps1',
            'repair_network_issues.ps1',
            'repair_security_issues.ps1'
        )
        $forbidden = @(
            'Remove-CimInstance',
            'icacls /reset',
            'schtasks /delete',
            'netsh int ip reset',
            'Local Area Connection'
        )
        foreach ($file in $files) {
            $text = Get-Content -LiteralPath (Get-RescueScriptPath -Name $file) -Raw
            foreach ($token in $forbidden) {
                $text.Contains($token) | Should -BeFalse -Because "$file still contains $token"
            }
        }
    }
}

Describe 'PSScriptAnalyzer' {
    It 'reports no errors or warnings for the rescue scripts and tests' {
        Import-Module PSScriptAnalyzer
        $settings = Join-Path $script:Root 'PSScriptAnalyzerSettings.psd1'
        $watch = [System.Diagnostics.Stopwatch]::StartNew()
        $findings = @(Invoke-ScriptAnalyzer -Path $script:Root -Settings $settings -Recurse -Severity @('Error', 'Warning'))
        $watch.Stop()
        $watch.Elapsed.TotalSeconds | Should -BeLessThan 120
        if ($findings.Count -gt 0) {
            $report = $findings | ForEach-Object { '{0}:{1} {2}' -f $_.ScriptName, $_.Line, $_.RuleName }
            throw ($report -join [Environment]::NewLine)
        }
    }
}
