# No live storage commands. The only deletion target is a Pester-owned fixture.
BeforeAll {
    . (Join-Path $PSScriptRoot 'RepairTestHelpers.ps1')
    $script:StorageRoot = Get-RescueRoot
}

Describe 'Storage preview and packaging' {
    It 'previews <_> without extracting or running a repair' -ForEach @(
        'repair_drive_quick', 'repair_drive_mid', 'repair_drive_max', 'repair_drive',
        'Misc\repair_volumes', 'optimize_drives', 'optimize_ntfs',
        'free_space_quick', 'free_space_mid', 'free_space_max', 'free_space_cleanup'
    ) {
        $cmd = Join-Path $script:StorageRoot "$_.cmd"
        $info = New-Object Diagnostics.ProcessStartInfo
        $info.FileName = $env:ComSpec
        $info.UseShellExecute = $false
        $info.RedirectStandardOutput = $true
        $info.RedirectStandardInput = $true
        $info.EnvironmentVariables['WINDOWSRESCUE_EXTRACT'] = Join-Path $TestDrive 'unexpected.ps1'
        $fake = [IO.Directory]::CreateDirectory((Join-Path $TestDrive 'fake-Windows')).FullName
        $fakeBin = [IO.Directory]::CreateDirectory((Join-Path $fake 'System32')).FullName
        $info.EnvironmentVariables['SystemRoot'] = $fake
        $info.EnvironmentVariables['windir'] = $fake
        $info.EnvironmentVariables['PATH'] = $fakeBin
        $info.EnvironmentVariables['PATHEXT'] = '.CMD'
        $info.WorkingDirectory = $fakeBin
        $cases = @('/dryrun', '""', '"" "" -WhatIf', '/dryrun "" extra')
        if ($_ -in 'repair_drive', 'free_space_cleanup') { $cases += 'max "" "" -WhatIf', 'mid /dryrun "" extra' }
        foreach ($argLine in $cases) {
            $info.Arguments = "/d /c `"`"$cmd`" $argLine`""
            $process = [Diagnostics.Process]::Start($info)
            try {
                $process.StandardInput.Close()
                if (-not $process.WaitForExit(5000)) { $process.Kill(); throw "Timeout: $cmd" }
                if ($argLine -eq '/dryrun') {
                    $process.ExitCode | Should -Be 0
                    $process.StandardOutput.ReadToEnd() | Should -Match 'Dry run'
                } else {
                    $process.ExitCode | Should -Be 2
                }
            }
            finally { $process.Dispose() }
            Test-Path -LiteralPath (Join-Path $TestDrive 'unexpected.ps1') | Should -BeFalse
        }
    }

    It 'previews the checked-in <_> without requiring elevation' -ForEach @(
        'powershell\repair_drive', 'powershell\optimize_drives',
        'powershell\free_space_cleanup', 'powershell\repair_volumes'
    ) {
        function New-Item { throw 'Preview attempted a write.' }
        function Add-Content { throw 'Preview attempted a write.' }
        function Get-Volume { throw 'Preview entered live workflow.' }
        function Get-ChildItem { throw 'Preview entered live workflow.' }
        function Start-Process { throw 'Preview attempted a native tool.' }
        $result = & (Join-Path $script:StorageRoot "$_.ps1") -DryRun 6>&1
        $LASTEXITCODE | Should -Be 0
        [string]$result | Should -Match 'Dry run'
    }
}

Describe 'Repair outcomes and restart consent' {
    BeforeAll {
        . (Join-Path $script:StorageRoot 'powershell\repair_volumes.ps1')
        . (Join-Path $script:StorageRoot 'powershell\repair_drive.ps1')
    }
    It 'only spot-fixes an explicit provider request' {
        foreach ($status in 'ScanErrorsFoundNeedSpotFix', 'ScanErrorsFixedOnlineAlsoNeedSpotFix') {
            Test-ScanNeedsFix $status | Should -Be 'repair'
        }
        foreach ($status in 'NoErrorsFound', 'ScanNoErrorsFound', 'ScanErrorsFoundAndFixedOnline', 'ErrorsFixed') {
            Test-ScanNeedsFix $status | Should -Be 'clean'
        }
        foreach ($status in 'Failed', 'ScanNeedsRetry', 'NeedOfflineScanAndFix', 'NotNoErrorsFound', 'ErrorsFound on the volume') {
            Test-ScanNeedsFix $status | Should -Be 'unknown'
        }
    }
    It 'does not escalate ambiguous or unexpected native statuses' {
        foreach ($code in 2, 3, 5, 255, -1) {
            $plan = Get-DriveRepairPlan NTFS mid -ScanExit $code
            $plan.Action | Should -Be 'done'
            $plan.PromptReboot | Should -BeFalse
        }
    }
    It 'dispatches the installed provider enum and rejects incomplete or plural results' {
        # Invoke-DriveRepair stringifies the scan result; fixture strings match the provider names.
        function Test-Path { return $true }
        function Write-RescueLog {}
        function Get-Volume {
            [pscustomobject]@{ DriveType = 'Fixed'; DriveLetter = $env:SystemDrive[0]; FileSystem = 'NTFS' }
        }
        function Repair-Volume { ,@($states) }
        function Invoke-Chkdsk { throw 'Unexpected chkdsk.' }
        function Start-Process { throw 'Unexpected native launch.' }
        $seen = @{ Prompt = 0 }
        function Confirm-Repair { $seen.Prompt++; return $false }
        foreach ($case in @(
            @{ States = @('ScanNoErrorsFound'); Code = 0; Prompts = 0 }
            @{ States = @('ScanErrorsFoundNeedSpotFix'); Code = 2; Prompts = 1 }
            @{ States = @('ScanNeedsRetry'); Code = 1; Prompts = 0 }
            @{ States = @(); Code = 1; Prompts = 0 }
            @{ States = @('ScanNoErrorsFound', 'ScanErrorsFoundNeedSpotFix'); Code = 1; Prompts = 0 }
        )) {
            $states = $case.States
            $seen.Prompt = 0
            (Invoke-DriveRepair -Level mid) | Should -Be $case.Code
            $seen.Prompt | Should -Be $case.Prompts
        }
    }

    It 'requests reboot only for scheduled state plus separate consent: <Status>, <Consent>' -ForEach @(
        @{ Status = 0; Consent = $true; Reboots = 0; Code = 0 }
        @{ Status = 1; Consent = $false; Reboots = 0; Code = 0 }
        @{ Status = 1; Consent = $true; Reboots = 1; Code = 0 }
        @{ Status = 5; Consent = $true; Reboots = 0; Code = 5 }
        @{ Status = $null; Consent = $true; Reboots = 0; Code = 1 }
    ) {
        # Local functions hide all system and logging boundaries in this call.
        function Test-Path { return $true }
        function Write-RescueLog { }
        function Get-Volume {
            [pscustomobject]@{ DriveType = 'Fixed'; DriveLetter = $env:SystemDrive[0]; FileSystem = 'FAT32'; Path = 'test-volume' }
        }
        function Get-CimInstance { [pscustomobject]@{ DeviceID = 'test-volume' } }
        function Invoke-Chkdsk { throw 'Unexpected native check.' }
        function Invoke-CimMethod { [pscustomobject]@{ ReturnValue = $Status } }
        function Confirm-Repair { param($Prompt) if ($Prompt -like 'Repair scheduled.*') { return $Consent }; return $true }
        $calls = @{ Restart = 0 }
        function Start-Process {
            param($ArgumentList)
            $ArgumentList -contains '/f' | Should -BeFalse
            $ArgumentList[2] | Should -Be '0'
            $calls.Restart++
            [pscustomobject]@{ ExitCode = 0 }
        }
        (Invoke-DriveRepair -Level mid) | Should -Be $Code
        $calls.Restart | Should -Be $Reboots
    }
}

Describe 'Temp deletion boundaries' {
    BeforeAll {
        . (Join-Path $script:StorageRoot 'powershell\free_space_cleanup.ps1')
    }
    BeforeEach {
        $script:RescueLog = Join-Path $TestDrive 'storage-cleanup.log'
    }
    It 'pins the directory against replacement during traversal' {
        $pinned = [IO.Directory]::CreateDirectory((Join-Path $TestDrive 'pinned')).FullName
        $moved = Join-Path $TestDrive 'moved'
        $lock = Open-TempDirectory $pinned
        try { { [IO.Directory]::Move($pinned, $moved) } | Should -Throw }
        finally { $lock.Dispose() }
        [IO.Directory]::Move($pinned, $moved)
        [IO.Directory]::Exists($moved) | Should -BeTrue
    }
    It 'removes ordinary nested files but never traverses a junction or a junction ancestor' {
        $tree = [IO.Directory]::CreateDirectory((Join-Path $TestDrive 'owned')).FullName
        $nested = [IO.Directory]::CreateDirectory((Join-Path $tree 'nested')).FullName
        $outside = [IO.Directory]::CreateDirectory((Join-Path $TestDrive 'other')).FullName
        $outsideChild = [IO.Directory]::CreateDirectory((Join-Path $outside 'child')).FullName
        $marker = Join-Path $outsideChild 'keep.txt'
        [IO.File]::WriteAllText($marker, 'preserved')
        [IO.File]::WriteAllText((Join-Path $nested 'ordinary.txt'), 'delete')
        $link = Join-Path $nested 'junction'
        New-Item -ItemType Junction -Path $link -Target $outside | Out-Null
        try {
            { Remove-TempContent (Join-Path $link 'child') } | Should -Throw
            Remove-TempContent $tree | Should -BeGreaterThan 0
            [IO.File]::Exists((Join-Path $nested 'ordinary.txt')) | Should -BeFalse
            [IO.File]::ReadAllText($marker) | Should -Be 'preserved'
            [IO.Directory]::Exists($link) | Should -BeTrue
        }
        finally {
            [IO.Directory]::Delete($link, $false)
        }
    }
    It 'rejects roots, paths with traversal, and relative paths' {
        foreach ($path in @('C:\', '\\server\share\Temp', 'Temp')) {
            Test-TempRootPath $path | Should -BeFalse
        }
        $sentinel = [IO.Directory]::CreateDirectory((Join-Path $TestDrive 'sentinel')).FullName
        $child = [IO.Directory]::CreateDirectory((Join-Path $sentinel 'child')).FullName
        $marker = Join-Path $sentinel 'keep.txt'
        [IO.File]::WriteAllText($marker, 'preserved')
        { Remove-TempContent "$child\.." } | Should -Throw
        [IO.File]::ReadAllText($marker) | Should -Be 'preserved'
    }
}

Describe 'Optimization drive identity' {
    BeforeAll {
        . (Join-Path $script:StorageRoot 'powershell\optimize_drives.ps1')
    }
    It 'excludes removable, unlettered, unsupported and malformed volumes' {
        function Get-Volume {
            [pscustomobject]@{ DriveType = 'Fixed'; DriveLetter = 'D'; FileSystem = 'NTFS'; UniqueId = 'disk-D' }
            [pscustomobject]@{ DriveType = 'Removable'; DriveLetter = 'E'; FileSystem = 'NTFS' }
            [pscustomobject]@{ DriveType = 'Fixed'; DriveLetter = ''; FileSystem = 'NTFS' }
            [pscustomobject]@{ DriveType = 'Fixed'; DriveLetter = 'F'; FileSystem = 'RAW' }
            [pscustomobject]@{ DriveType = 'Fixed'; DriveLetter = '/C'; FileSystem = 'NTFS' }
        }
        $targets = @(Get-DriveOptimizationTarget)
        $targets.Count | Should -Be 1
        $targets[0].DriveLetter | Should -Be 'D'
        $targets[0].UniqueId | Should -Be 'disk-D'
    }
    It 'rejects a reassigned drive letter before launching the native command' {
        function Get-Volume { [pscustomobject]@{ DriveType = 'Fixed'; DriveLetter = 'D'; FileSystem = 'NTFS'; UniqueId = 'replacement' } }
        $selected = [pscustomobject]@{ DriveLetter = 'D'; FileSystem = 'NTFS'; UniqueId = 'original' }
        Test-OptimizationTarget $selected | Should -BeFalse
        $selected.UniqueId = 'replacement'
        Test-OptimizationTarget $selected | Should -BeTrue
    }
    It 'refuses a first-disk guess when the physical match is ambiguous' {
        function Get-Partition { [pscustomobject]@{ DiskNumber = 0 } }
        function Get-Disk { [pscustomobject]@{ UniqueId = 'same-id' } }
        function Get-PhysicalDisk {
            [pscustomobject]@{ UniqueId = 'same-id'; MediaType = 'HDD' }
            [pscustomobject]@{ UniqueId = 'same-id'; MediaType = 'SSD' }
        }
        Get-SystemMediaType | Should -Be 'Unknown'
    }
}

Describe 'Disk Cleanup profile isolation' {
    BeforeEach {
        $script:ProfileModule = 'StorageProfile_' + [guid]::NewGuid().ToString('N')
        $null = Import-RescueScriptFunction -Path (Get-RescueScriptPath 'free_space_cleanup.ps1') -Name $script:ProfileModule
    }
    AfterEach { Remove-Module $script:ProfileModule -Force }
    It 'excludes the Temp handler before starting cleanmgr with a custom Temp' {
        $seen = @{}
        Set-RescueCommand $script:ProfileModule Write-RescueLog {}
        Set-RescueCommand $script:ProfileModule Invoke-CleanupProfile {
            param($Base, $Categories)
            $Base | Should -Be 'unused'
            $seen.Handlers = $Categories
            return 0
        }.GetNewClosure()
        Set-RescueCommand $script:ProfileModule Invoke-TempRootCleanup {
            param($Roots)
            $seen.Roots = $Roots
            return 0
        }.GetNewClosure()
        & (Get-Module $script:ProfileModule) {
            param($custom) Invoke-SelectedCleanup max 'unused' @('Thumbnail Cache', 'Temporary Files') $custom $custom
        } $TestDrive
        $seen.Handlers | Should -Be @('Thumbnail Cache')
        $seen.Roots | Should -Be @((Join-Path ([Environment]::GetFolderPath('Windows')) 'Temp'))
    }
    It 'attempts both roots after one lock failure and reports a partial cleanup' {
        $seen = New-Object 'System.Collections.Generic.List[string]'
        Set-RescueCommand $script:ProfileModule Write-RescueLog {}
        Set-RescueCommand $script:ProfileModule Remove-TempContent {
            param($Path)
            $seen.Add($Path)
            if ($seen.Count -eq 1) { throw 'Fixture lock denied.' }
            return 0
        }.GetNewClosure()
        $roots = @(Join-Path $TestDrive 'one'; Join-Path $TestDrive 'two')
        $count = & (Get-Module $script:ProfileModule) { param($items) Invoke-TempRootCleanup $items } $roots
        $count | Should -Be 1
        $seen.ToArray() | Should -Be $roots
    }
    It 'never borrows a used profile or enables an unlisted handler, and removes only its own flags on failure' {
        $state = @{ Written = @(); Removed = @(); Invoked = $false }
        Set-RescueCommand $script:ProfileModule Get-Random { 9999 }
        Set-RescueCommand $script:ProfileModule Write-RescueLog {}
        Set-RescueCommand $script:ProfileModule Get-ChildItem {
            foreach ($handler in 'Rollback', 'Temporary Files') {
                $key = [pscustomobject]@{ PSChildName = $handler; PSPath = $handler }
                $key | Add-Member ScriptMethod GetValueNames { @('StateFlags9999') }
                $key
            }
        }
        Set-RescueCommand $script:ProfileModule New-ItemProperty {
            param($LiteralPath, $Name)
            $state.Written += "$LiteralPath/$Name"
        }.GetNewClosure()
        Set-RescueCommand $script:ProfileModule Remove-ItemProperty {
            param($LiteralPath, $Name)
            $state.Removed += "$LiteralPath/$Name"
        }.GetNewClosure()
        Set-RescueCommand $script:ProfileModule Start-Process {
            param($ArgumentList)
            $state.Invoked = $ArgumentList
            throw 'Test launch failure'
        }.GetNewClosure()
        { & (Get-Module $script:ProfileModule) { Invoke-CleanupProfile 'unused' @('Temporary Files') } } | Should -Throw '*Test launch failure*'
        $state.Written | Should -Be 'Temporary Files/StateFlags0001'
        $state.Removed | Should -Be $state.Written
        $state.Invoked | Should -Be '/sagerun:1'
    }
}
