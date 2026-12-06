# No entry point or repair utility is run. Execute only selected batch helpers
# against canned DiskPart output and ordinary files in a private Pester folder.
BeforeAll {
    $script:Boot = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\repair_boot.cmd'))
    function Get-BootBlock {
        param([string]$Name)
        $pattern = '(?ms)^:' + [regex]::Escape($Name) + '\r?\n.*?(?=^:|\z)'
        $match = [regex]::Match($script:Boot, $pattern)
        if (-not $match.Success) { throw "Missing batch label: $Name" }
        return $match.Value
    }

    function Assert-ProbeClosure {
        param([string]$Text)
        $code = $Text -replace '(?im)^\s*rem(?:\s[^\r\n]*)?\r?$', ''
        $labels = [regex]::Matches($code, '(?im)^:([\w]+)\s*$') | ForEach-Object { $_.Groups[1].Value }
        foreach ($ref in [regex]::Matches($code, '(?im)\b(?:call\s+:|goto\s+:?)([\w]+)')) {
            if ($labels -notcontains $ref.Groups[1].Value) { throw "Unresolved probe label: $($ref.Groups[1].Value)" }
        }
        if ($code -match '(?im)^\s*(?:call\s+)?(?:diskpart|chkdsk|dism|sfc|bcdedit|bcdboot|bootsect|bootrec|mountvol|manage-bde)(?:\.exe)?\s') {
            throw 'Refusing to launch a fixture containing a native storage or servicing command'
        }
    }

    function Invoke-BootFixture {
        param([string[]]$Rows, [string[]]$Commands, [hashtable]$Seeds = @{}, [switch]$ConsentProbe)
        $dir = (New-Item -ItemType Directory -Path (Join-Path $TestDrive ([guid]::NewGuid().ToString('N')))).FullName
        $allowed = @('single_disk', 'read_disk_id', 'validate_disk_id', 'strip_hex', 'digits_only', 'is_digits', 'strip_digit',
            'read_partition_volume', 'volume_fields', 'is_letter', 'inspect_candidate', 'disk_check_ok',
            'unique_name', 'unique_name_loop', 'restore_bcd', 'preserve_partial_bcd', 'partial_bcd_failed',
            'rename_bcd_file', 'info', 'dp_begin', 'dp_add', 'do_all', 'all_stopped', 'record_outcome', 'scratch_cleanup',
            'verify_targets', 'dism_restore', 'verify_image_target', 'verify_default_loader', 'locate_bootsect')
        $body = @('@echo off', 'setlocal EnableExtensions EnableDelayedExpansion',
            'set "WORKDIR=%CD%"', 'set "DP_OUT=fixture.txt"', 'set "DP_SCRIPT=commands.txt"', 'set "LOGFILE=session.log"',
            'set "BCD_PATH=%CD%\test.bcd"', 'set "SCRATCH="', 'set "SWAP_DURING_WAIT="', 'set "SWAP_DURING_PROMPT="',
            'set "SYS_PART="', 'set "TARGET_DISK=2"', 'set "CANDIDATE=3"', 'set "WR_UN_MAX=3"', 'set "IDENTITY_RC=0"')
        $body += $Commands
        $body += @('exit /b !errorlevel!', ':dp_run', 'exit /b 0',
            ':verify_windows_identity', 'exit /b !IDENTITY_RC!',
            ':verify_mapping', 'if defined SWAP_DURING_WAIT set IDENTITY_RC=1', 'exit /b 0',
            ':find_dism_source', 'if defined SWAP_DURING_PROMPT set IDENTITY_RC=1', 'exit /b 0',
            ':restore_image', '>native_restore.txt echo invoked', 'exit /b 0',
            ':ask_yn', 'set "ALL_MEM=Y"', 'set "%~2=!ANSWER!"', 'if "%~2"=="ALL_MEM" set "ALL_MEM=Y"', 'exit /b 0',
            ':ask_surface', 'exit /b 0',
            ':run_chkdsk', '>>trace.txt echo chkdsk', 'exit /b !CHECK_RC!',
            ':run_sfcdism', '>>trace.txt echo servicing', 'exit /b !SERVICE_RC!',
            ':run_startup', '>>trace.txt echo startup', 'exit /b !STARTUP_RC!',
            ':run_memdiag', '>>trace.txt echo memory', 'exit /b 0', ':finish', 'exit /b !SESSION_RC!')
        if ($ConsentProbe) {
            $allowed += 'startup_operation', 'memdiag_operation'
            $body += @(':resolve_boot_mode', 'set "BOOT_MODE=UEFI"', 'exit /b 0',
                ':mount_system_partition', '>>trace.txt echo mount', 'exit /b 0',
                ':bcd_backup', '>>trace.txt echo backup', 'exit /b 1',
                ':check_memdiag_entry', 'exit /b 0', ':schedule_memdiag', ':check_boot_partition',
                ':rebuild_bcd', ':verify_boot', ':write_boot_code', 'exit /b 9')
        } else {
            $allowed += 'bcd_backup'
        }
        foreach ($name in $allowed) { $body += Get-BootBlock $name }
        foreach ($entry in $Seeds.GetEnumerator()) {
            if ($entry.Key -notmatch '^[\w.-]+$' -or $entry.Key -in '.', '..') { throw 'Invalid fixture name' }
            [IO.File]::WriteAllBytes((Join-Path $dir $entry.Key), $entry.Value)
        }
        [IO.File]::WriteAllLines((Join-Path $dir 'fixture.txt'), [string[]]$Rows, [Text.Encoding]::ASCII)
        $text = ($body -join "`n") -replace '\r?\n', "`r`n"
        Assert-ProbeClosure $text
        [IO.File]::WriteAllText((Join-Path $dir 'probe.cmd'), $text, [Text.Encoding]::ASCII)
        $process = New-Object Diagnostics.Process
        $process.StartInfo.FileName = $env:ComSpec
        $process.StartInfo.Arguments = '/d /c probe.cmd'
        $process.StartInfo.WorkingDirectory = $dir
        $process.StartInfo.UseShellExecute = $false
        $process.StartInfo.RedirectStandardOutput = $true
        try {
            [void]$process.Start()
            if (-not $process.WaitForExit(10000)) {
                $process.Kill()
                throw 'Boot fixture timed out'
            }
            return [pscustomobject]@{ Code = $process.ExitCode; Output = $process.StandardOutput.ReadToEnd(); Dir = $dir }
        } finally {
            $process.Dispose()
        }
    }
}

Describe 'Offline boot target identification' {
    It 'accepts exactly one disk row and rejects missing or spanned layouts' {
        $row = '  Disk 12  Online          476 GB      0 B        *'
        (Invoke-BootFixture @($row) @('call :single_disk', 'if not "!FOUND_DISK!"=="12" exit /b 9')).Code | Should -Be 0
        (Invoke-BootFixture @($row, '  Disk 2   Online') @('call :single_disk')).Code | Should -Be 1
        (Invoke-BootFixture @('  Datentrager 12') @('call :single_disk')).Code | Should -Be 1
    }

    It 'only accepts complete Disk ID fields' {
        foreach ($id in @('13A0B1FD', '{A4BD0000-6001-4B01-83E2-DA9787D87564}', 'a4bd0000-6001-4b01-83e2-da9787d87564')) {
            (Invoke-BootFixture @("Disk ID: $id") @('call :read_disk_id')).Code | Should -Be 0 -Because $id
        }
        foreach ($line in @('Label: {A4BD0000-6001-4B01-83E2-DA9787D87564}', 'Disk ID: xyz', 'Disk ID: A163', 'Disk ID: 00000000')) {
            (Invoke-BootFixture @($line) @('call :read_disk_id')).Code | Should -Be 1
        }
    }

    It 'identifies a correctly typed ESP, with or without a pre-existing letter' {
        $row = '  Volume 4     S   SYSTEM       FAT32  Partition    260 MB  Healthy    Hidden'
        $type = 'Type    : c12a7328-f81f-11d2-ba4b-00a0c93ec93b'
        $cmd = @('set "DISK_STYLE=GPT"', 'set "PART_KIND=System"', 'call :inspect_candidate', 'if errorlevel 1 exit /b 4')
        (Invoke-BootFixture @($type, $row) ($cmd + 'if not "!SYS_VOL!/!SYS_DRIVE!"=="4/S:" exit /b 5')).Code | Should -Be 0
        (Invoke-BootFixture @($type, $row.Replace(' S ', '   ')) ($cmd + 'if defined SYS_DRIVE exit /b 6')).Code | Should -Be 0
        (Invoke-BootFixture @($type, $row) ($cmd + 'call :inspect_candidate')).Code | Should -Be 1
        (Invoke-BootFixture @($type, $row, $row) $cmd).Code | Should -Be 4
        (Invoke-BootFixture @('Type : 07', $row) $cmd).Code | Should -Be 4
        (Invoke-BootFixture @($type, $row.Replace('FAT32', 'NTFS ')) $cmd).Code | Should -Be 4
    }

    It 'requires a single active primary NTFS BIOS partition' {
        $row = '  Volume 6     C   Windows      NTFS   Partition    450 GB  Healthy'
        $cmd = @('set "DISK_STYLE=MBR"', 'set "PART_KIND=Primary"', 'call :inspect_candidate')
        (Invoke-BootFixture @('Type  : 07', 'Active: Yes', $row) ($cmd + 'if not "!SYS_PART!/!SYS_DRIVE!"=="3/C:" exit /b 5')).Code | Should -Be 0
        (Invoke-BootFixture @('Type  : 07', 'Active: Yes', $row) ($cmd + 'call :inspect_candidate')).Code | Should -Be 1
        (Invoke-BootFixture @('Type  : 07', 'Active: No', $row) ($cmd + 'if defined SYS_PART exit /b 6')).Code | Should -Be 0
        (Invoke-BootFixture @('Type  : 07', 'Unknown', $row) $cmd).Code | Should -Be 1
        foreach ($label in @('SYSTEM!', '!X! Disk', 'A&B %X%!')) {
            $literal = $row.Replace('Windows     ', $label.PadRight(12))
            (Invoke-BootFixture @('Type  : 07', 'Active: Yes', $literal) $cmd).Code | Should -Be 0 -Because $label
        }
    }

    It 'requires both device and osdevice to refer to the selected Windows volume' {
        $rows = @('path   \Windows\system32\winload.efi', 'osdevice   partition=C:')
        $cmd = @('set WIN_DRIVE=C:', 'set BOOT_MODE=UEFI', 'copy fixture.txt bcd_default.txt >nul', 'call :verify_default_loader')
        (Invoke-BootFixture ($rows + 'device   partition=C:') $cmd).Code | Should -Be 0
        (Invoke-BootFixture ($rows + 'device   partition=D:') $cmd).Code | Should -Be 1
        (Invoke-BootFixture $rows $cmd).Code | Should -Be 1
    }

    It 'does not select a bootsect executable from the launch directory, PATH, or an external media root' {
        $run = Invoke-BootFixture @('unused') @(
            'md image\Windows\System32', 'md external\boot', 'md image\boot', 'set "TOOL_DIR=%CD%\image\Windows\System32"',
            'set "SystemDrive=%CD%\external"', 'set "PATH=%CD%\external\boot;%PATH%"',
            '>bootsect.exe echo untrusted', '>external\boot\bootsect.exe echo untrusted',
            'set "HAVE_BOOTSECT=%CD%\bootsect.exe"', 'call :locate_bootsect', 'if defined HAVE_BOOTSECT exit /b 8',
            '>image\boot\bootsect.exe echo trusted-location-fixture', 'call :locate_bootsect',
            'if /i not "!HAVE_BOOTSECT!"=="%CD%\image\boot\bootsect.exe" exit /b 9'
        )
        $run.Code | Should -Be 0
    }
}

Describe 'Boot recovery safety and failure propagation' {
    It 'preserves successive independent BCD backups and restores their exact contents' {
        $first = [byte[]](32, 0, 128, 26, 255, 13, 10)
        $second = [byte[]](9, 255, 1, 0, 13, 10, 32)
        $run = Invoke-BootFixture @('unused') @(
            'set "WIN_DRIVE=%CD%"', 'set "BCD_PATH=%CD%\test.bcd"', 'copy /b first.bin test.bcd >nul',
            'call :bcd_backup', 'if errorlevel 1 exit /b 8', 'copy /b /y second.bin test.bcd >nul',
            'call :bcd_backup', 'if errorlevel 1 exit /b 8', '>test.bcd echo changed', 'call :restore_bcd'
        ) -Seeds @{ 'first.bin' = $first; 'second.bin' = $second }
        $run.Code | Should -Be 0
        [IO.File]::ReadAllBytes((Join-Path $run.Dir 'repair_boot_bcd.1\BCD')) | Should -Be $first
        [IO.File]::ReadAllBytes((Join-Path $run.Dir 'repair_boot_bcd.2\BCD')) | Should -Be $second
        [IO.File]::ReadAllBytes((Join-Path $run.Dir 'test.bcd')) | Should -Be $second
    }

    It 'halts on uncertain filesystem outcomes and exhausted names' {
        foreach ($rc in @(0, 1, 2, 3, 5, 255)) {
            (Invoke-BootFixture @('unused') @("set RC=$rc", 'call :disk_check_ok')).Code | Should -Be ([int]($rc -gt 1))
        }
        (Invoke-BootFixture @('unused') @('md scratch.1', 'set WR_UN_MAX=1', 'set RESULT=stale',
                'call :unique_name scratch RESULT', 'if defined RESULT exit /b 7')).Code | Should -Be 1
    }

    It 'restores an absent store to absence without deleting a failed rebuild' {
        $run = Invoke-BootFixture @('unused') @(
            'set "BCD_PATH=%CD%\test.bcd"', 'call :bcd_backup', 'if errorlevel 1 exit /b 8',
            '>test.bcd echo incomplete', 'call :restore_bcd'
        )
        $run.Code | Should -Be 0
        Test-Path -LiteralPath (Join-Path $run.Dir 'test.bcd') | Should -BeFalse
        [IO.File]::ReadAllText((Join-Path $run.Dir 'test.bcd.failed.1')).Trim() | Should -Be 'incomplete'
    }

    It 'refuses a rollback when the destination changed' {
        $run = Invoke-BootFixture @('unused') @(
            'set "WIN_DRIVE=%CD%"', 'set "BCD_PATH=%CD%\test.bcd"', '>test.bcd echo original',
            'call :bcd_backup', 'if errorlevel 1 exit /b 8', '>test.bcd echo different', 'set SWAP_DURING_WAIT=1', 'call :restore_bcd'
        )
        $run.Code | Should -Be 1
        [IO.File]::ReadAllText((Join-Path $run.Dir 'test.bcd')).Trim() | Should -Be 'different'
        [IO.File]::ReadAllText((Join-Path $run.Dir 'repair_boot_bcd.1\BCD')).Trim() | Should -Be 'original'
    }

    It 'removes only its own scratch and refuses cleanup on a changed volume' {
        foreach ($identity in @(0, 1)) {
            $run = Invoke-BootFixture @('unused') @(
                'md scratch.1', '>scratch.1\keep.txt echo existing', 'call :unique_name scratch SCRATCH', 'md "!SCRATCH!"',
                '>"!SCRATCH!\temp.txt" echo owned', "set IDENTITY_RC=$identity", 'set IMAGE_RC=0', 'call :scratch_cleanup'
            )
            $run.Code | Should -Be $identity
            Test-Path -LiteralPath (Join-Path $run.Dir 'scratch.1\keep.txt') | Should -BeTrue
            Test-Path -LiteralPath (Join-Path $run.Dir 'scratch.2\temp.txt') | Should -Be ([bool]$identity)
        }
    }

    It 'does not invoke RestoreHealth if the selected volume changes during source selection' {
        foreach ($swap in @('', '1')) {
            $run = Invoke-BootFixture @('unused') @("set SWAP_DURING_PROMPT=$swap", 'set IMAGE_RC=0',
                'call :dism_restore', 'if not "!errorlevel!"=="!IMAGE_RC!" exit /b 9', 'exit /b !IMAGE_RC!')
            $run.Code | Should -Be ([int][bool]$swap)
            Test-Path -LiteralPath (Join-Path $run.Dir 'native_restore.txt') | Should -Be (-not $swap)
        }
    }

    It 'stops both actual operations before mounting on N and reaches backup only after mounting on Y' {
        foreach ($operation in 'startup_operation', 'memdiag_operation') {
            foreach ($answer in 'N', 'Y') {
                $run = Invoke-BootFixture @('unused') @("set ANSWER=$answer", '>test.bcd echo store', "call :$operation") -ConsentProbe
                $trace = Join-Path $run.Dir 'trace.txt'
                if ($answer -eq 'N') {
                    $run.Code | Should -Be 2
                    Test-Path -LiteralPath $trace | Should -BeFalse
                } else {
                    $run.Code | Should -Be 1 # The backup stub intentionally fails here.
                    ([IO.File]::ReadAllLines($trace) -join ',') | Should -Be 'mount,backup'
                }
            }
        }
    }

    It 'rejects generated probes with missing labels or unmocked storage utilities' {
        { Assert-ProbeClosure "call :missing`r`n" } | Should -Throw '*Unresolved*'
        { Assert-ProbeClosure "  diskpart /s commands.txt`r`n" } | Should -Throw '*native storage*'
    }

    It 'runs no subsequent operation after a failure or cancellation in Run All' {
        foreach ($case in @(
                @{ Check = 1; Service = 0; Startup = 0; Code = 1; Trace = 'chkdsk' }
                @{ Check = 0; Service = 1; Startup = 0; Code = 1; Trace = 'chkdsk,servicing' }
                @{ Check = 0; Service = 0; Startup = 2; Code = 2; Trace = 'chkdsk,servicing,startup' }
                @{ Check = 0; Service = 0; Startup = 0; Code = 0; Trace = 'chkdsk,servicing,startup,memory' }
            )) {
            $run = Invoke-BootFixture @('unused') @('set SESSION_RC=0', "set CHECK_RC=$($case.Check)",
                "set SERVICE_RC=$($case.Service)", "set STARTUP_RC=$($case.Startup)", 'goto do_all')
            $run.Code | Should -Be $case.Code
            (([IO.File]::ReadAllLines((Join-Path $run.Dir 'trace.txt'))) -join ',') | Should -Be $case.Trace
        }
    }

    It 'never formats, chooses a substitute disk, or uses implicit bootrec targets' {
        $script:Boot | Should -Not -Match '(?im)^\s*(?:call :dp_add "\s*(?:format|clean|delete|create)\b|bootrec(?:\.exe)?\b|format(?:\.com)?\s)'
        $script:Boot | Should -Not -Match 'manual_pick|ask_number|if /i "%SystemDrive%"=="X:"'
        (Get-BootBlock 'mount_system_partition') | Should -Match '(?s)EXPECTED=.*?call :detect_environment.*?if not "!EXPECTED!".*?exit /b 1.*?assign letter='
        (Get-BootBlock 'unmount_system_partition') | Should -Match '(?s)if not defined SYS_MOUNTED exit /b 0.*?call :verify_mapping.*?if errorlevel 1 goto unmount_failed.*?remove letter='
    }

    It 'requires consent before mounting, backs up before writes, and stops Run All on cancellation' {
        foreach ($op in @('startup_operation', 'memdiag_operation')) {
            (Get-BootBlock $op) | Should -Match '(?s)call :resolve_boot_mode.*?call :ask_yn.*?exit /b 2.*?call :mount_system_partition.*?call :bcd_backup'
        }
        (Get-BootBlock 'do_all') | Should -Match 'call :run_startup\r?\nif errorlevel 1 goto all_stopped\r?\nif /i "!ALL_MEM!"=="Y"'
        (Get-BootBlock 'startup_operation') | Should -Match 'call :check_boot_partition\r?\nif errorlevel 1'
        (Get-BootBlock 'run_sfcdism') | Should -Match '(?s)call :unique_name.*? SCRATCH\r?\nif errorlevel 1 goto scratch_failed\r?\nmd "!SCRATCH!".*?if errorlevel 1 goto scratch_failed'
    }
}
