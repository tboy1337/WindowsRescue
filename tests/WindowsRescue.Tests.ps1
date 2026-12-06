# Static and pure-function checks. These tests do not run chkdsk, DISM, cleanmgr,
# netsh resets, winget upgrade, or the hardening script.
$ErrorActionPreference = 'Stop'

Describe 'Winget update result codes' {
    It 'treats both forms of 0x8A15002B as no applicable update' {
        $unsigned = [uint32]::Parse('8A15002B', [Globalization.NumberStyles]::AllowHexSpecifier)
        $signed = [BitConverter]::ToInt32([BitConverter]::GetBytes($unsigned), 0)
        $unsigned | Should -Be 2316632107
        $signed | Should -Be -1978335189
        $cmd = Get-Content -LiteralPath (Join-Path $PSScriptRoot '..\update_windows_programs.cmd') -Raw
        $cmd | Should -Match '-1978335189'
        $cmd | Should -Match '2316632107'
        $cmd | Should -Not -Match '2316135511'
    }
}

Describe 'PATH cleaner' {
    BeforeAll {
        . (Join-Path $PSScriptRoot 'RepairTestHelpers.ps1')
        $script:PathScript = Export-RescueScript -CommandPath (Join-Path $PSScriptRoot '..\repair_path.cmd') -Name 'path'
        . $script:PathScript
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

    It 'preserves REG_EXPAND_SZ when the value is written and read back' {
        $root = [Microsoft.Win32.Registry]::CurrentUser
        $sub = 'Software\WindowsRescuePathTest'
        try {
            Set-PathState -Root $root -SubKey $sub -Kind ([Microsoft.Win32.RegistryValueKind]::ExpandString) -Value '%SystemRoot%\System32'
            $state = Get-PathState -Root $root -SubKey $sub
            $state.Kind | Should -Be ([Microsoft.Win32.RegistryValueKind]::ExpandString)
            $state.Value | Should -Be '%SystemRoot%\System32'
        }
        finally {
            $root.DeleteSubKeyTree($sub, $false)
        }
    }
}

Describe 'Drive repair decisions' {
    BeforeAll {
        . (Join-Path $PSScriptRoot 'RepairTestHelpers.ps1')
        $script:DriveScript = Export-RescueScript -CommandPath (Join-Path $PSScriptRoot '..\repair_drive.cmd') -Name 'drive'
        . $script:DriveScript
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
        $dirty = Get-DriveRepairPlan -FileSystem 'NTFS' -Level 'mid' -ScanExit 3
        $dirty.Arguments -join ' ' | Should -Be '/spotfix'
        $dirty.PromptReboot | Should -BeTrue
    }

    It 'uses a surface scan for NTFS max and a bad-cluster scan only when asked' {
        $surface = Get-DriveRepairPlan -FileSystem 'NTFS' -Level 'max'
        $surface.Arguments -join ' ' | Should -Be '/r /x'
        $bad = Get-DriveRepairPlan -FileSystem 'NTFS' -Level 'max' -BadClusters $true
        $bad.Arguments -join ' ' | Should -Be '/b /x'
    }

    It 'keeps FAT checks read-only on quick and offline on mid and max' {
        (Get-DriveRepairPlan -FileSystem 'FAT32' -Level 'quick').PromptReboot | Should -BeFalse
        (Get-DriveRepairPlan -FileSystem 'FAT32' -Level 'mid').Arguments -join ' ' | Should -Be '/f /x'
        (Get-DriveRepairPlan -FileSystem 'FAT32' -Level 'max').Arguments -join ' ' | Should -Be '/r /x'
    }

    It 'does not schedule chkdsk for an unsupported file system' {
        (Get-DriveRepairPlan -FileSystem 'ReFS' -Level 'max').Action | Should -Be 'unsupported'
    }

    It 'does not contain an immediate one-second reboot' {
        $cmd = Get-Content -LiteralPath (Join-Path $PSScriptRoot '..\repair_drive.cmd') -Raw
        $cmd | Should -Not -Match 'shutdown /r /t 1'
    }
}

Describe 'optimize_windows arguments' {
    BeforeAll {
        . (Join-Path $PSScriptRoot 'RepairTestHelpers.ps1')
        $env:OPTWIN_NORUN = '1'
        $script:OptimizeScript = Export-RescueScript -CommandPath (Join-Path $PSScriptRoot '..\optimize_windows.cmd') -Name 'optimize'
        . $script:OptimizeScript
    }

    AfterAll {
        Remove-Item Env:OPTWIN_NORUN -ErrorAction SilentlyContinue
    }

    It 'parses /all without applying tweaks' {
        $opt = ConvertFrom-ArgumentString -Text '/all /dryrun'
        $opt['Mouse'] | Should -BeTrue
        $opt['Cpu'] | Should -BeTrue
        $opt['SysMain'] | Should -BeTrue
        $opt['Tdr'] | Should -BeTrue
        $opt['DryRun'] | Should -BeTrue
        $opt['Undo'] | Should -BeFalse
    }
}

Describe 'Safety guards' {
    It 'does not delete profiles, reset the stack, or delete tasks from the report scripts' {
        $root = Resolve-Path (Join-Path $PSScriptRoot '..')
        $files = @(
            'repair_user_account_issues.cmd',
            'repair_network_issues.cmd',
            'repair_security_issues.cmd'
        )
        $forbidden = @(
            'Remove-CimInstance',
            'icacls /reset',
            'schtasks /delete',
            'netsh int ip reset',
            'Local Area Connection'
        )
        foreach ($file in $files) {
            $text = Get-Content -LiteralPath (Join-Path $root $file) -Raw
            foreach ($token in $forbidden) {
                $text.Contains($token) | Should -BeFalse -Because "$file still contains $token"
            }
        }
    }
}

Describe 'System information and Wi-Fi helpers' {
    BeforeAll {
        . (Join-Path $PSScriptRoot 'RepairTestHelpers.ps1')
        $script:InfoScript = Export-RescueScript -CommandPath (Join-Path $PSScriptRoot '..\Misc\get_system_info.cmd') -Name 'sysinfo'
        . $script:InfoScript
        $script:WifiScript = Export-RescueScript -CommandPath (Join-Path $PSScriptRoot '..\Misc\WiFiPasswords.cmd') -Name 'wifi'
        . $script:WifiScript
    }

    It 'names DDR4 and DDR5 from the SMBIOS memory type' {
        Get-MemoryTypeName -SmbiosType 26 | Should -Be 'DDR4'
        Get-MemoryTypeName -SmbiosType 34 | Should -Be 'DDR5'
    }

    It 'reads a Wi-Fi key from profile XML and treats a missing key as open' {
        $xml = '<WLANProfile><MSM><security><sharedKey><keyMaterial>secret-value</keyMaterial></sharedKey></security></MSM></WLANProfile>'
        Get-WifiKeyFromProfileXml -Xml $xml | Should -Be 'secret-value'
        $open = '<WLANProfile><MSM><security><authEncryption><authentication>open</authentication></authEncryption></security></MSM></WLANProfile>'
        Get-WifiKeyFromProfileXml -Xml $open | Should -BeNullOrEmpty
    }
}
