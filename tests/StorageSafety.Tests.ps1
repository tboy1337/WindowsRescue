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
        if ($_ -in 'repair_drive', 'free_space_cleanup') { $cases += 'max "" "" -WhatIf', 'mid /dryrun "" extra', 'quick /dryrun "" extra' }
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
        Set-RescueCommand $script:ProfileModule Clear-DefenderCleanupFolder { return 0 }
        Set-RescueCommand $script:ProfileModule Clear-ThumbnailCache { return 0 }
        Set-RescueCommand $script:ProfileModule Clear-D3DShaderCache { return 0 }
        Set-RescueCommand $script:ProfileModule Clear-DownloadedProgramFolder { return 0 }
        Set-RescueCommand $script:ProfileModule Clear-InternetCacheFolder { return 0 }
        Set-RescueCommand $script:ProfileModule Clear-DeliveryOptimizationCache { return 0 }
        Set-RescueCommand $script:ProfileModule Clear-RecycleBinContent { return 0 }
        Set-RescueCommand $script:ProfileModule Invoke-ComponentStoreCleanup { return 0 }
        & (Get-Module $script:ProfileModule) {
            param($custom) Invoke-SelectedCleanup max 'unused' @('Windows Error Reporting Files', 'Temporary Files') $custom $custom
        } $TestDrive
        $seen.Handlers | Should -Be @('Windows Error Reporting Files')
        $seen.Roots | Should -Contain (Join-Path ([Environment]::GetFolderPath('Windows')) 'Temp')
        $seen.Roots | Should -Not -Contain $TestDrive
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
            param($LiteralPath, $Name, $Value)
            $state.Written += "$LiteralPath/$Name=$Value"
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
        { & (Get-Module $script:ProfileModule) { Invoke-CleanupProfile 'unused' @('Temporary Files') } } | Should -Throw '*Disk Cleanup failed for: Temporary Files*'
        $state.Written | Should -Be @('Rollback/StateFlags0001=0', 'Temporary Files/StateFlags0001=0', 'Temporary Files/StateFlags0001=2', 'Temporary Files/StateFlags0001=0')
        $state.Removed | Should -Be @('Rollback/StateFlags0001', 'Temporary Files/StateFlags0001')
        $state.Invoked | Should -Be '/sagerun:1'
    }

    It 'runs each selected handler in its own cleanmgr pass' {
        $state = @{ Written = @(); Invoked = New-Object 'System.Collections.Generic.List[string]' }
        Set-RescueCommand $script:ProfileModule Get-Random { 1 }
        Set-RescueCommand $script:ProfileModule Write-RescueLog {}
        Set-RescueCommand $script:ProfileModule Get-ChildItem {
            foreach ($handler in 'Rollback', 'Temporary Files', 'Update Cleanup') {
                $key = [pscustomobject]@{ PSChildName = $handler; PSPath = $handler }
                $key | Add-Member ScriptMethod GetValueNames { @() }
                $key
            }
        }
        Set-RescueCommand $script:ProfileModule New-ItemProperty {
            param($LiteralPath, $Name, $Value)
            $state.Written += "$LiteralPath/$Name=$Value"
        }.GetNewClosure()
        Set-RescueCommand $script:ProfileModule Remove-ItemProperty { }
        Set-RescueCommand $script:ProfileModule Start-Process {
            param($ArgumentList)
            $enabled = @($state.Written | Where-Object { $_ -like '*/StateFlags0001=2' })
            $state.Invoked.Add(($enabled[-1] + ' ' + $ArgumentList))
            return [pscustomobject]@{ Id = 1; Handle = [IntPtr]::Zero; HasExited = $true; ExitCode = 0; TotalProcessorTime = [TimeSpan]::Zero }
        }.GetNewClosure()
        Set-RescueCommand $script:ProfileModule Wait-CleanupProcess { return 0 }
        $code = & (Get-Module $script:ProfileModule) { Invoke-CleanupProfile 'unused' @('Temporary Files', 'Update Cleanup') }
        $code | Should -Be 0
        $state.Invoked.ToArray() | Should -Be @('Temporary Files/StateFlags0001=2 /sagerun:1', 'Update Cleanup/StateFlags0001=2 /sagerun:1')
    }

    It 'does not select the hanging Windows Defender Disk Cleanup handler' {
        $text = [IO.File]::ReadAllText((Get-RescueScriptPath 'free_space_cleanup.ps1'))
        $start = $text.IndexOf('$categories = @(')
        $end = $text.IndexOf('$base = ')
        $start | Should -BeGreaterThan -1
        $end | Should -BeGreaterThan $start
        $text.Substring($start, $end - $start) | Should -Not -Match 'Windows Defender'
        $text.Substring($start, $end - $start) | Should -Not -Match 'Thumbnail Cache'
        $text.Substring($start, $end - $start) | Should -Not -Match 'D3D Shader Cache'
        $text.Substring($start, $end - $start) | Should -Not -Match 'Downloaded Program Files'
        $text.Substring($start, $end - $start) | Should -Not -Match 'Temporary Files'
        $text.Substring($start, $end - $start) | Should -Not -Match 'Internet Cache Files'
        $text.Substring($start, $end - $start) | Should -Not -Match 'Delivery Optimization Files'
        $text.Substring($start, $end - $start) | Should -Not -Match 'Recycle Bin'
        $text.Substring($start, $end - $start) | Should -Not -Match 'Language Pack'
        $text.Substring($start, $end - $start) | Should -Match 'Update Cleanup'
        $text | Should -Match 'Clear-DefenderCleanupFolder'
        $text | Should -Match 'Clear-ThumbnailCache'
        $text | Should -Match 'Clear-D3DShaderCache'
        $text | Should -Match 'Clear-DownloadedProgramFolder'
        $text | Should -Match 'Clear-InternetCacheFolder'
        $text | Should -Match 'Clear-DeliveryOptimizationCache'
        $text | Should -Match 'Clear-RecycleBinContent'
        $text | Should -Match 'Invoke-TempRootCleanup'
        $text | Should -Match 'Invoke-ComponentStoreCleanup'
        $text | Should -Match '/StartComponentCleanup'
        $text | Should -Match 'Missing profile flags fall back'
        $text | Should -Match 'one at a time'
        $text | Should -Match '\$null = \$process\.Handle'
        $text | Should -Match 'exited without an exit code'
    }

    It 'returns a non-zero native exit code after the cleanup process ends' {
        Set-RescueCommand $script:ProfileModule Write-RescueLog {}
        $process = Start-Process -FilePath "$env:SystemRoot\System32\cmd.exe" -ArgumentList '/c', 'exit 7' -PassThru -NoNewWindow
        $null = $process.Handle
        $code = & (Get-Module $script:ProfileModule) {
            param($running) Wait-CleanupProcess -Process $running -Name 'Fixture cleanup' -TimeoutSec 30 -StallSec 30
        } $process
        $code | Should -Be 7
    }

    It 'fails when the cleanup process exit code cannot be read' {
        Set-RescueCommand $script:ProfileModule Write-RescueLog {}
        $process = Start-Process -FilePath "$env:SystemRoot\System32\cmd.exe" -ArgumentList '/c', 'exit 7' -PassThru -NoNewWindow
        $deadline = (Get-Date).AddSeconds(10)
        while (-not $process.HasExited -and (Get-Date) -lt $deadline) {
            Start-Sleep -Milliseconds 50
            $process.Refresh()
        }
        $process.HasExited | Should -BeTrue
        $process.ExitCode | Should -BeNullOrEmpty
        {
            & (Get-Module $script:ProfileModule) {
                param($running) Wait-CleanupProcess -Process $running -Name 'Fixture cleanup' -TimeoutSec 30 -StallSec 30
            } $process
        } | Should -Throw '*exited without an exit code*'
    }

    It 'deletes D3D shader cache files and keeps the folder' {
        $root = Join-Path $TestDrive 'd3d-clean'
        $null = New-Item -ItemType Directory -Path $root
        [IO.File]::WriteAllText((Join-Path $root 'shader.bin'), 'gone')
        Set-RescueCommand $script:ProfileModule Write-RescueLog {}
        $failed = & (Get-Module $script:ProfileModule) { param($path) Clear-D3DShaderCache -CachePath $path } $root
        $failed | Should -Be 0
        Test-Path -LiteralPath $root | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $root 'shader.bin') | Should -BeFalse
    }

    It 'deletes Downloaded Program Files contents and keeps the folder' {
        $root = Join-Path $TestDrive 'dlpf-clean'
        $null = New-Item -ItemType Directory -Path $root
        [IO.File]::WriteAllText((Join-Path $root 'legacy.ocx'), 'gone')
        Set-RescueCommand $script:ProfileModule Write-RescueLog {}
        $failed = & (Get-Module $script:ProfileModule) { param($path) Clear-DownloadedProgramFolder -FolderPath $path } $root
        $failed | Should -Be 0
        Test-Path -LiteralPath $root | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $root 'legacy.ocx') | Should -BeFalse
    }

    It 'deletes thumbnail cache files and leftover cleanup folders' {
        $root = Join-Path $TestDrive 'thumb-clean'
        $thumbDelete = Join-Path $root 'ThumbCacheToDelete'
        $iconDelete = Join-Path $root 'IconCacheToDelete'
        $null = New-Item -ItemType Directory -Path $thumbDelete, $iconDelete
        [IO.File]::WriteAllText((Join-Path $root 'thumbcache_256.db'), 'gone')
        [IO.File]::WriteAllText((Join-Path $root 'iconcache_32.db'), 'gone')
        [IO.File]::WriteAllText((Join-Path $root 'keep.txt'), 'keep')
        [IO.File]::WriteAllText((Join-Path $thumbDelete 'thumbcache_96.db'), 'gone')
        [IO.File]::WriteAllText((Join-Path $iconDelete 'iconcache_16.db'), 'gone')
        Set-RescueCommand $script:ProfileModule Write-RescueLog {}
        $failed = & (Get-Module $script:ProfileModule) { param($path) Clear-ThumbnailCache -ExplorerPath $path } $root
        $failed | Should -Be 0
        Test-Path -LiteralPath $root | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $root 'keep.txt') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $root 'thumbcache_256.db') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $root 'iconcache_32.db') | Should -BeFalse
        Test-Path -LiteralPath $thumbDelete | Should -BeFalse
        Test-Path -LiteralPath $iconDelete | Should -BeFalse
    }

    It 'deletes Defender cleanup folder contents and keeps the folders' {
        $root = Join-Path $TestDrive 'defender-clean'
        $local = Join-Path $root 'LocalCopy'
        $support = Join-Path $root 'Support'
        $null = New-Item -ItemType Directory -Path $local, $support
        [IO.File]::WriteAllText((Join-Path $local 'copy.bin'), 'gone')
        [IO.File]::WriteAllText((Join-Path $support 'trace.log'), 'gone')
        Set-RescueCommand $script:ProfileModule Write-RescueLog {}
        Set-RescueCommand $script:ProfileModule Test-Path { param($LiteralPath) $LiteralPath -eq 'FixtureBase\Windows Defender' }
        Set-RescueCommand $script:ProfileModule Get-ItemProperty {
            param($LiteralPath, $Name)
            if ($LiteralPath -ne 'FixtureBase\Windows Defender') { throw "Unexpected path $LiteralPath" }
            if ($Name -ne 'Folder') { throw "Unexpected property $Name" }
            [pscustomobject]@{ Folder = ($local + '|' + $support) }
        }.GetNewClosure()
        $failed = & (Get-Module $script:ProfileModule) { Clear-DefenderCleanupFolder -Base 'FixtureBase' }
        $failed | Should -Be 0
        Test-Path -LiteralPath $local | Should -BeTrue
        Test-Path -LiteralPath $support | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $local 'copy.bin') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $support 'trace.log') | Should -BeFalse
    }

    It 'deletes Internet cache files and keeps the folder' {
        $root = Join-Path $TestDrive 'inet-clean'
        $null = New-Item -ItemType Directory -Path $root
        [IO.File]::WriteAllText((Join-Path $root 'page.bin'), 'gone')
        Set-RescueCommand $script:ProfileModule Write-RescueLog {}
        $failed = & (Get-Module $script:ProfileModule) { param($path) Clear-InternetCacheFolder -CachePath $path } $root
        $failed | Should -Be 0
        Test-Path -LiteralPath $root | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $root 'page.bin') | Should -BeFalse
    }

    It 'falls back to the Delivery Optimization cache folder when the cmdlet is missing' {
        $root = Join-Path $TestDrive 'do-clean'
        $null = New-Item -ItemType Directory -Path $root
        [IO.File]::WriteAllText((Join-Path $root 'chunk.bin'), 'gone')
        Set-RescueCommand $script:ProfileModule Write-RescueLog {}
        Set-RescueCommand $script:ProfileModule Get-Command { return $null }
        $failed = & (Get-Module $script:ProfileModule) { param($path) Clear-DeliveryOptimizationCache -CachePath $path } $root
        $failed | Should -Be 0
        Test-Path -LiteralPath $root | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $root 'chunk.bin') | Should -BeFalse
    }

    It 'treats an already empty Recycle Bin as a successful clear' {
        Set-RescueCommand $script:ProfileModule Write-RescueLog {}
        Set-RescueCommand $script:ProfileModule Clear-RecycleBin { throw 'The Recycle Bin is empty.' }
        $failed = & (Get-Module $script:ProfileModule) { Clear-RecycleBinContent }
        $failed | Should -Be 0
    }
}
