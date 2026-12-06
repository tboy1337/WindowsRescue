# Static and pure-function checks. These tests do not run chkdsk, DISM, cleanmgr,
# netsh resets, winget upgrade, Store repair, or the hardening changes.
$ErrorActionPreference = 'Stop'

BeforeAll {
    . (Join-Path $PSScriptRoot 'RepairTestHelpers.ps1')
    $script:Root = Get-RescueRoot
}

Describe 'Checked-in scripts match the batch files' {
    It 'matches the PowerShell <Name> still embedded in the batch file' -ForEach @(
        @{ Name = 'repair_path.ps1' }
        @{ Name = 'repair_drive.ps1' }
        @{ Name = 'repair_certificates.ps1' }
        @{ Name = 'repair_network_issues.ps1' }
        @{ Name = 'repair_security_issues.ps1' }
        @{ Name = 'repair_user_account_issues.ps1' }
        @{ Name = 'optimize_windows.ps1' }
        @{ Name = 'optimize_drives.ps1' }
        @{ Name = 'update_windows.ps1' }
        @{ Name = 'update_windows_store.ps1' }
        @{ Name = 'reset_windows_update.ps1' }
        @{ Name = 'free_space_cleanup.ps1' }
        @{ Name = 'Misc\WiFiPasswords.ps1' }
        @{ Name = 'Misc\get_system_info.ps1' }
        @{ Name = 'Misc\print_queue_viewer.ps1' }
        @{ Name = 'Misc\repair_volumes.ps1' }
    ) {
        $command = Join-Path $script:Root ([System.IO.Path]::ChangeExtension($Name, '.cmd'))
        $checkedIn = Get-RescueScriptPath -Name $Name
        $extracted = Join-Path $TestDrive ('extract_' + [guid]::NewGuid().ToString('N') + '.ps1')
        $previous = $env:WINDOWSRESCUE_EXTRACT
        $env:WINDOWSRESCUE_EXTRACT = $extracted
        try {
            & "$env:SystemRoot\System32\cmd.exe" /c $command
            $LASTEXITCODE | Should -Be 0
            $fresh = [System.IO.File]::ReadAllBytes($extracted)
            $stored = [System.IO.File]::ReadAllBytes($checkedIn)
            $fresh.Length | Should -Be $stored.Length
            [Convert]::ToBase64String([System.Security.Cryptography.SHA256]::Create().ComputeHash($fresh)) |
                Should -Be ([Convert]::ToBase64String([System.Security.Cryptography.SHA256]::Create().ComputeHash($stored)))
        }
        finally {
            if ($null -eq $previous) {
                Remove-Item Env:WINDOWSRESCUE_EXTRACT -ErrorAction SilentlyContinue
            }
            else {
                $env:WINDOWSRESCUE_EXTRACT = $previous
            }
        }
    }
}

Describe 'Inline commands match the batch files' {
    It 'keeps one checked-in script for every -Command string' {
        $commands = @(Get-ChildItem -LiteralPath $script:Root -Filter '*.cmd' -File)
        $commands += @(Get-ChildItem -LiteralPath (Join-Path $script:Root 'Misc') -Filter '*.cmd' -File)
        $payloads = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
        foreach ($command in $commands) {
            foreach ($payload in @(Get-EmbeddedCommandText -CommandPath $command.FullName)) {
                [void]$payloads.Add($payload)
            }
        }
        $copies = @(Get-ChildItem -LiteralPath (Join-Path $script:Root 'ps') -Filter '*.ps1' -File)
        $copies += @(Get-Item -LiteralPath (Join-Path $script:Root 'Misc\Invoke-SpeechMessage.ps1'))
        $texts = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
        foreach ($copy in $copies) {
            $text = [System.IO.File]::ReadAllText($copy.FullName).TrimEnd("`r", "`n")
            [void]$texts.Add($text)
        }
        $payloads.Count | Should -Be $texts.Count
        foreach ($payload in $payloads) {
            $texts.Contains($payload) | Should -BeTrue
        }
    }
}

Describe 'Batch files still embed their PowerShell' {
    It 'writes <Name> to a temp file instead of calling the checked-in copy' -ForEach @(
        @{ Name = 'repair_path' }
        @{ Name = 'repair_drive' }
        @{ Name = 'repair_certificates' }
        @{ Name = 'repair_network_issues' }
        @{ Name = 'repair_security_issues' }
        @{ Name = 'repair_user_account_issues' }
        @{ Name = 'optimize_windows' }
        @{ Name = 'optimize_drives' }
        @{ Name = 'update_windows' }
        @{ Name = 'update_windows_store' }
        @{ Name = 'reset_windows_update' }
        @{ Name = 'free_space_cleanup' }
        @{ Name = 'Misc\WiFiPasswords' }
        @{ Name = 'Misc\get_system_info' }
        @{ Name = 'Misc\print_queue_viewer' }
        @{ Name = 'Misc\repair_volumes' }
    ) {
        $command = Join-Path $script:Root "$Name.cmd"
        $text = [System.IO.File]::ReadAllText($command)
        $text | Should -Match '(?m)^:write_ps1'
        $text | Should -Match '%TEMP%'
        $text | Should -Not -Match ([regex]::Escape("$Name.ps1"))
    }

    It 'leaves the elevation, stamp, and hardening commands inline' {
        $update = [System.IO.File]::ReadAllText((Join-Path $script:Root 'update_windows.cmd'))
        $store = [System.IO.File]::ReadAllText((Join-Path $script:Root 'update_windows_store.cmd'))
        $harden = [System.IO.File]::ReadAllText((Join-Path $script:Root 'harden_windows.cmd'))
        $update | Should -Match '-Command "'
        $store | Should -Match '-Command "'
        $harden | Should -Match 'Checkpoint-Computer'
        $update | Should -Not -Match 'Request-ProcessElevation\.ps1'
        $harden | Should -Not -Match 'Harden-SaveState\.ps1'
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
        $sub = 'Software\WindowsRescuePathTest'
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
        $sub = 'Software\WindowsRescuePathLimit'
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
        $sub = 'Software\WindowsRescuePathRepair'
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

    It 'spot-fixes NTFS only after a scan that was not clean' {
        $clean = Get-DriveRepairPlan -FileSystem 'NTFS' -Level 'mid' -ScanExit 0
        $clean.Action | Should -Be 'done'
        $alsoClean = Get-DriveRepairPlan -FileSystem 'ntfs' -Level 'mid' -ScanExit 1
        $alsoClean.Action | Should -Be 'done'
        $dirty = Get-DriveRepairPlan -FileSystem 'NTFS' -Level 'mid' -ScanExit 3
        $dirty.Arguments -join ' ' | Should -Be '/spotfix'
        $dirty.PromptReboot | Should -BeTrue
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
        $script:PreviousNorun = $env:OPTWIN_NORUN
        $env:OPTWIN_NORUN = '1'
        $scriptBlock = [scriptblock]::Create([System.IO.File]::ReadAllText((Get-RescueScriptPath -Name 'optimize_windows.ps1')))
        if (Get-Module -Name RescueOptimize) { Remove-Module -Name RescueOptimize -Force }
        $module = New-Module -Name RescueOptimize -ScriptBlock $scriptBlock
        Import-Module -ModuleInfo $module -Force -Global -DisableNameChecking
    }

    AfterAll {
        Remove-Module -Name RescueOptimize -Force -ErrorAction SilentlyContinue
        if ($null -eq $script:PreviousNorun) {
            Remove-Item Env:OPTWIN_NORUN -ErrorAction SilentlyContinue
        }
        else {
            $env:OPTWIN_NORUN = $script:PreviousNorun
        }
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
            Add-Baseline -Entry @{ Key = 'Reg|one'; Type = 'Registry'; Value = 1 }
            Add-Baseline -Entry @{ Key = 'Reg|one'; Type = 'Registry'; Value = 9 }
        }
        Set-RescueScriptVariable -ModuleName RescueOptimize -VariableName Baseline -Value (New-Object System.Collections.Generic.List[object])
        $count = & (Get-Module RescueOptimize) { Import-Baseline; $script:Baseline.Count }
        $count | Should -Be 1
        $key = & (Get-Module RescueOptimize) { [string]$script:Baseline[0].Key }
        $key | Should -Be 'Reg|one'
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
        . (Join-Path $script:Root 'Misc\get_system_info.ps1')
        . (Join-Path $script:Root 'Misc\WiFiPasswords.ps1')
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
        . (Join-Path $script:Root 'Misc\repair_volumes.ps1')
    }

    It 'classifies scan text' {
        Test-ScanNeedsFix -Result '' | Should -Be 'empty'
        Test-ScanNeedsFix -Result 'NoErrorsFound' | Should -Be 'clean'
        Test-ScanNeedsFix -Result 'ScanAndFixRequired' | Should -Be 'repair'
        Test-ScanNeedsFix -Result 'ErrorsFound on the volume' | Should -Be 'repair'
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

    It 'starts a stopped service and skips a disabled one' {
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
        $disabled | Should -BeTrue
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
        foreach ($token in @('-syncWithWU', '-generateSSTFromWU', '-verifyCTL', 'AuthRootWU', 'DisallowedWU', '-urlcache', '-PolicyCache', '-repairstore')) {
            $text.Contains($token) | Should -BeTrue -Because "the certificate script should contain $token"
        }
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
        $code = & (Get-Module RescueDrives) { Invoke-Defrag -Arguments @('/C', '/O', '/H') }
        $code | Should -Be 4
        $seen.Arguments -join ' ' | Should -Be '/C /O /H'
    }

    It 'reports an unknown media type when no physical disk is returned' {
        Set-RescueCommand -ModuleName RescueDrives -CommandName Get-Partition -Body { }
        $media = & (Get-Module RescueDrives) { Get-SystemMediaType }
        $media | Should -Be 'Unknown'
    }

    It 'runs boot optimization only for a hard disk' {
        $text = [System.IO.File]::ReadAllText((Get-RescueScriptPath -Name 'optimize_drives.ps1'))
        $text | Should -Match "Invoke-Defrag -Arguments @\('/C', '/O', '/H'\)"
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
        $result = & (Get-Module RescueNetwork) { param($Exe) Invoke-Native -FilePath $Exe -ArgumentList @('/d', '/c', 'echo rescue-net & exit 4') } $env:ComSpec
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
        $restart | Should -BeTrue
        $watch.Elapsed.TotalSeconds | Should -BeLessThan 3
    }

    It 'imports PSWindowsUpdate when it is already installed' {
        $env:RESCUE_IMPORTED = '0'
        Set-RescueCommand -ModuleName RescueWindowsUpdate -CommandName Get-Module -Body { [pscustomobject]@{ Name = 'PSWindowsUpdate' } }
        Set-RescueCommand -ModuleName RescueWindowsUpdate -CommandName Import-Module -Body { $env:RESCUE_IMPORTED = '1' }
        Set-RescueCommand -ModuleName RescueWindowsUpdate -CommandName Install-Module -Body { throw 'should not install' }
        & (Get-Module RescueWindowsUpdate) { Install-WindowsUpdateModule }
        $env:RESCUE_IMPORTED | Should -Be '1'
    }

    It 'trusts the gallery only while PSWindowsUpdate is installed' {
        $log = Join-Path $TestDrive 'gallery.txt'
        if (Test-Path -LiteralPath $log) { Remove-Item -LiteralPath $log -Force }
        $env:RESCUE_POLICY_LOG = $log
        Set-RescueCommand -ModuleName RescueWindowsUpdate -CommandName Get-Module -Body { $null }
        Set-RescueCommand -ModuleName RescueWindowsUpdate -CommandName Install-PackageProvider -Body { }
        Set-RescueCommand -ModuleName RescueWindowsUpdate -CommandName Get-PSRepository -Body {
            [pscustomobject]@{ InstallationPolicy = 'Untrusted' }
        }
        Set-RescueCommand -ModuleName RescueWindowsUpdate -CommandName Set-PSRepository -Body {
            param($Name, $InstallationPolicy)
            $null = $Name
            Add-Content -LiteralPath $env:RESCUE_POLICY_LOG -Value $InstallationPolicy
        }
        Set-RescueCommand -ModuleName RescueWindowsUpdate -CommandName Install-Module -Body { }
        Set-RescueCommand -ModuleName RescueWindowsUpdate -CommandName Import-Module -Body { }
        & (Get-Module RescueWindowsUpdate) { Install-WindowsUpdateModule }
        [System.IO.File]::ReadAllLines($log) | Should -Be @('Trusted', 'Untrusted')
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

    It 'recommends repair only when the health check finds a critical problem' {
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
    }
}

Describe 'Print queue helpers' {
    BeforeAll {
        Import-RescueScriptFunction -Path (Join-Path $script:Root 'Misc\print_queue_viewer.ps1') -Name RescuePrint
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
            $text = [System.IO.File]::ReadAllText((Join-Path $script:Root 'Misc\print_queue_viewer.ps1'))
            $text | Should -Match 'IsInputRedirected'
        }
    }
}

Describe 'Inline command behavior' {
    It 'reports a denied elevation' {
        $env:SCRIPT_PATH = 'C:\WindowsRescue\update_windows.cmd'
        $env:SCRIPT_ARGS = ''
        $result = @(Invoke-RescueInline -Path (Join-Path $script:Root 'ps\Request-ProcessElevation.ps1') -Prelude {
                function Start-Process { throw 'denied' }
            })
        $result[-1] | Should -Be 1
        ($result -join ' ') | Should -Match 'denied'
    }

    It 'builds the elevation argument list' {
        $env:SCRIPT_PATH = 'C:\WindowsRescue\update_windows.cmd'
        $env:SCRIPT_ARGS = '/includedrivers'
        $record = Join-Path $TestDrive 'elevation.txt'
        $env:RESCUE_ELEVATION_LOG = $record
        Invoke-RescueInline -Path (Join-Path $script:Root 'ps\Request-ProcessElevation.ps1') -Prelude {
            function Start-Process {
                param($FilePath, $Verb, $ArgumentList)
                $line = '{0}|{1}|{2}' -f $FilePath, $Verb, ($ArgumentList -join ' ')
                Set-Content -LiteralPath $env:RESCUE_ELEVATION_LOG -Value $line
            }
        } | Should -Be 0
        $logged = [System.IO.File]::ReadAllText($record)
        $logged | Should -Match ([regex]::Escape($env:ComSpec))
        $logged | Should -Match 'RunAs'
        $logged | Should -Match 'call "C:\\WindowsRescue\\update_windows.cmd" /includedrivers'
    }

    It 'prints both timestamp formats' {
        $compact = Invoke-RescueInline -Path (Join-Path $script:Root 'ps\Get-RescueStamp_yyyyMMdd-HHmmss.ps1')
        $underscored = Invoke-RescueInline -Path (Join-Path $script:Root 'ps\Get-RescueStamp_yyyyMMdd_HHmmss.ps1')
        $compact | Should -Match '^\d{8}-\d{6}$'
        $underscored | Should -Match '^\d{8}_\d{6}$'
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

    It 'passes TTS_MESSAGE to Speak' {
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
        $source = [System.IO.File]::ReadAllText((Join-Path $script:Root 'Misc\Invoke-SpeechMessage.ps1'))
        $source = $source.Replace('Add-Type -AssemblyName System.Speech; ', '')
        $source = $source.Replace('System.Speech.Synthesis.SpeechSynthesizer', 'RescueSpeechProbe')
        & ([scriptblock]::Create($source))
        [RescueSpeechProbe]::Spoken | Should -Be 'rescue-speech-test'
    }
}

Describe 'Hardening command behavior' {
    It 'records Defender, SMB, feature, and account state' {
        $backup = Join-Path $TestDrive 'backup'
        New-Item -ItemType Directory -Path $backup | Out-Null
        $env:BACKUP_DIR = $backup
        $code = Invoke-RescueInline -Path (Join-Path $script:Root 'ps\Harden-SaveState.ps1') -Prelude {
            function Get-MpPreference { [pscustomobject]@{ DisableRealtimeMonitoring = $false } }
            function Get-SmbServerConfiguration { [pscustomobject]@{ EnableSMB1Protocol = $false } }
            function Get-WindowsOptionalFeature { [pscustomobject]@{ FeatureName = 'SMB1Protocol'; State = 'Disabled' } }
            function Get-LocalUser { [pscustomobject]@{ Name = 'Guest'; Enabled = $false; SID = 'S-1-5-21-501' } }
        }
        $code | Should -Be 0
        $saved = [System.IO.File]::ReadAllText((Join-Path $backup 'prior_state_powershell.txt'))
        $saved | Should -Match 'Get-MpPreference'
        $saved | Should -Match 'Get-SmbServerConfiguration'
        $saved | Should -Match 'SMB1Protocol'
        $saved | Should -Match 'Local users'
    }

    It 'records an unavailable Defender preference and still exits 0' {
        $backup = Join-Path $TestDrive 'backup-unavailable'
        New-Item -ItemType Directory -Path $backup | Out-Null
        $env:BACKUP_DIR = $backup
        $code = Invoke-RescueInline -Path (Join-Path $script:Root 'ps\Harden-SaveState.ps1') -Prelude {
            function Get-MpPreference { throw 'defender missing' }
            function Get-SmbServerConfiguration { throw 'smb missing' }
            function Get-WindowsOptionalFeature { throw 'feature missing' }
            function Get-LocalUser { throw 'users missing' }
        }
        $code | Should -Be 0
        $saved = [System.IO.File]::ReadAllText((Join-Path $backup 'prior_state_powershell.txt'))
        $saved | Should -Match 'unavailable: defender missing'
    }

    It 'creates a restore point or reports that it was not created' {
        $created = @(Invoke-RescueInline -Path (Join-Path $script:Root 'ps\Harden-RestorePoint.ps1') -Prelude {
                function Checkpoint-Computer { }
            })
        $created[-1] | Should -Be 0
        ($created -join ' ') | Should -Match 'Restore point created'
        $failed = @(Invoke-RescueInline -Path (Join-Path $script:Root 'ps\Harden-RestorePoint.ps1') -Prelude {
                function Checkpoint-Computer { throw 'system restore is off' }
            })
        $failed[-1] | Should -Be 1
        $warned = @(Invoke-RescueInline -Path (Join-Path $script:Root 'ps\Harden-RestorePoint.ps1') -Prelude {
                function Checkpoint-Computer {
                    [CmdletBinding()]
                    param($Description, $RestorePointType)
                    $null = $Description, $RestorePointType
                    Write-Warning 'only one restore point is allowed every 24 hours'
                }
            })
        $warned[-1] | Should -Be 3
    }

    It 'skips Defender when the engine is off and verifies a normal configuration' {
        $skipped = @(Invoke-RescueInline -Path (Join-Path $script:Root 'ps\Harden-Defender.ps1') -Prelude {
                function Get-MpComputerStatus { [pscustomobject]@{ AMServiceEnabled = $false; AMRunningMode = 'Normal' } }
                function Set-MpPreference { throw 'should not change Defender' }
            })
        $skipped[-1] | Should -Be 3
        $passive = @(Invoke-RescueInline -Path (Join-Path $script:Root 'ps\Harden-Defender.ps1') -Prelude {
                function Get-MpComputerStatus { [pscustomobject]@{ AMServiceEnabled = $true; AMRunningMode = 'Passive' } }
                function Set-MpPreference { throw 'should not change Defender' }
            })
        $passive[-1] | Should -Be 3
        $verified = @(Invoke-RescueInline -Path (Join-Path $script:Root 'ps\Harden-Defender.ps1') -Prelude {
                function Get-MpComputerStatus { [pscustomobject]@{ AMServiceEnabled = $true; AMRunningMode = 'Normal' } }
                function Set-MpPreference { }
                function Get-MpPreference {
                    [pscustomobject]@{
                        DisableRealtimeMonitoring = $false
                        DisableBehaviorMonitoring = $false
                        DisableIOAVProtection    = $false
                        DisableScriptScanning    = $false
                        EnableNetworkProtection  = 'Enabled'
                        PUAProtection            = '1'
                    }
                }
            })
        $verified[-1] | Should -Be 0
        $blocked = @(Invoke-RescueInline -Path (Join-Path $script:Root 'ps\Harden-Defender.ps1') -Prelude {
                function Get-MpComputerStatus { [pscustomobject]@{ AMServiceEnabled = $true; AMRunningMode = 'Normal' } }
                function Set-MpPreference { }
                function Get-MpPreference {
                    [pscustomobject]@{
                        DisableRealtimeMonitoring = $true
                        DisableBehaviorMonitoring = $false
                        DisableIOAVProtection    = $false
                        DisableScriptScanning    = $false
                        EnableNetworkProtection  = 'Enabled'
                        PUAProtection            = 'Enabled'
                    }
                }
            })
        $blocked[-1] | Should -Be 2
    }

    It 'disables the SMB1 server only when the change sticks' {
        $done = Invoke-RescueInline -Path (Join-Path $script:Root 'ps\Harden-Smb1Server.ps1') -Prelude {
            function Set-SmbServerConfiguration { }
            function Get-SmbServerConfiguration { [pscustomobject]@{ EnableSMB1Protocol = $false } }
        }
        @($done)[-1] | Should -Be 0
        $stuck = Invoke-RescueInline -Path (Join-Path $script:Root 'ps\Harden-Smb1Server.ps1') -Prelude {
            function Set-SmbServerConfiguration { }
            function Get-SmbServerConfiguration { [pscustomobject]@{ EnableSMB1Protocol = $true } }
        }
        @($stuck)[-1] | Should -Be 2
        $broken = @(Invoke-RescueInline -Path (Join-Path $script:Root 'ps\Harden-Smb1Server.ps1') -Prelude {
                function Set-SmbServerConfiguration { throw 'access denied' }
            })
        $broken[-1] | Should -Be 1
    }

    It 'disables the SMB1 feature when it is enabled' {
        $idle = @(Invoke-RescueInline -Path (Join-Path $script:Root 'ps\Harden-Smb1Feature.ps1') -Prelude {
                function Get-WindowsOptionalFeature { [pscustomobject]@{ State = 'Disabled' } }
                function Disable-WindowsOptionalFeature { throw 'should not disable' }
            })
        $idle[-1] | Should -Be 0
        ($idle -join ' ') | Should -Match 'not enabled'
        $removed = @(Invoke-RescueInline -Path (Join-Path $script:Root 'ps\Harden-Smb1Feature.ps1') -Prelude {
                function Get-WindowsOptionalFeature { [pscustomobject]@{ State = 'Enabled' } }
                function Disable-WindowsOptionalFeature { [pscustomobject]@{ RestartNeeded = $true } }
            })
        $removed[-1] | Should -Be 0
        ($removed -join ' ') | Should -Match 'Restart required'
    }

    It 'disables the built-in Guest account when it is enabled' {
        $missing = @(Invoke-RescueInline -Path (Join-Path $script:Root 'ps\Harden-DisableGuest.ps1') -Prelude {
                function Get-LocalUser { @() }
                function Disable-LocalUser { throw 'should not disable' }
            })
        $missing[-1] | Should -Be 0
        $env:RESCUE_GUEST_CALLED = '0'
        $already = Invoke-RescueInline -Path (Join-Path $script:Root 'ps\Harden-DisableGuest.ps1') -Prelude {
            function Get-LocalUser { [pscustomobject]@{ Name = 'Guest'; Enabled = $false; SID = [pscustomobject]@{ Value = 'S-1-5-21-501' } } }
            function Disable-LocalUser { $env:RESCUE_GUEST_CALLED = '1' }
        }
        @($already)[-1] | Should -Be 0
        $env:RESCUE_GUEST_CALLED | Should -Be '0'
        $turnedOff = Invoke-RescueInline -Path (Join-Path $script:Root 'ps\Harden-DisableGuest.ps1') -Prelude {
            function Get-LocalUser { [pscustomobject]@{ Name = 'Guest'; Enabled = $true; SID = [pscustomobject]@{ Value = 'S-1-5-21-501' } } }
            function Disable-LocalUser { $env:RESCUE_GUEST_CALLED = '1' }
        }
        @($turnedOff)[-1] | Should -Be 0
        $env:RESCUE_GUEST_CALLED | Should -Be '1'
    }

    It 'sets NetBIOS off and reports an adapter that rejects the change' {
        $env:RESCUE_NETBIOS = '0'
        $ok = Invoke-RescueInline -Path (Join-Path $script:Root 'ps\Harden-DisableNetBios.ps1') -Prelude {
            function Get-ChildItem { [pscustomobject]@{ PSChildName = 'Tcpip_{1}'; PSPath = 'HKLM:\stub' } }
            function Set-ItemProperty { $env:RESCUE_NETBIOS = '1' }
            function Get-CimInstance { [pscustomobject]@{ Description = 'Ethernet' } }
            function Invoke-CimMethod { [pscustomobject]@{ ReturnValue = 0 } }
        }
        @($ok)[-1] | Should -Be 0
        $env:RESCUE_NETBIOS | Should -Be '1'
        $rejected = Invoke-RescueInline -Path (Join-Path $script:Root 'ps\Harden-DisableNetBios.ps1') -Prelude {
            function Get-ChildItem { [pscustomobject]@{ PSChildName = 'Tcpip_{1}'; PSPath = 'HKLM:\stub' } }
            function Set-ItemProperty { }
            function Get-CimInstance { [pscustomobject]@{ Description = 'Ethernet' } }
            function Invoke-CimMethod { [pscustomobject]@{ ReturnValue = 5 } }
        }
        @($rejected)[-1] | Should -Be 2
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
