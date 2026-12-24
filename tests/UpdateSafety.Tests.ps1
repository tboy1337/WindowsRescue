# Service operations are replaced in private modules; native repairs are tested
# against rewritten batch bodies with no system executable search path.
BeforeAll {
    . (Join-Path $PSScriptRoot 'RepairTestHelpers.ps1')
    $script:root = Get-RescueRoot
    foreach ($entry in @{ ResetSafety='reset_windows_update'; StoreSafety='update_windows_store'; UpdateSafety='update_windows' }.GetEnumerator()) {
        $null = Import-RescueScriptFunction -Name $entry.Key -Path (Get-RescueScriptPath ($entry.Value + '.ps1'))
    }

    function Invoke-BoundedChild {
        param([string]$File, [string]$Arguments, [string]$Directory)
        $p = [Diagnostics.Process]::new()
        try {
            $p.StartInfo.FileName = $File
            $p.StartInfo.Arguments = $Arguments
            $p.StartInfo.WorkingDirectory = $Directory
            $p.StartInfo.UseShellExecute = $false
            $p.StartInfo.CreateNoWindow = $true
            [void]$p.Start()
            if (-not $p.WaitForExit(15000)) { $p.Kill(); throw "Test process timed out: $File" }
            return $p.ExitCode
        } finally { $p.Dispose() }
    }

    function Invoke-StubbedPowerShell {
        param([string]$Body)
        $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($Body))
        Invoke-BoundedChild (Join-Path $PSHOME 'powershell.exe') "-NoProfile -NonInteractive -EncodedCommand $encoded" $TestDrive
    }

    function Invoke-IsolatedBatch {
        param([string]$Name, [string]$Stubs)
        $sandbox = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $sandbox
        $text = [IO.File]::ReadAllText((Join-Path $script:root "$Name.cmd"))
        $text = $text.Substring($text.IndexOf("`n:admin_ok"))
        $text = $text -replace '(?m)^for /f .*$', 'rem timestamp stub'
        $text = $text -replace '(?m)^timeout .*$', 'exit /b 0'
        $text = $text.Replace('cmd /c type', 'type').Replace('cmd /c findstr', 'findstr')
        $text = $text.Replace('findstr /', ('"' + [Environment]::SystemDirectory + '\findstr.exe" /'))
        $text = $text.Replace('"%SystemRoot%\System32\wbem\winmgmt.exe"', 'call :native wmi')
        $text = $text.Replace('"%SystemRoot%\System32\choice.exe"', 'call :native choice')
        $text = $text -replace '(?m)^dism /', 'call :native dism /'
        $text = $text -replace '(?m)^sfc /', 'call :native sfc /'
        $text = $text -replace '(?m)^w32tm /', 'call :native w32tm /'
        $text = $text -replace '(?m)^reg export ', 'call :native reg export '
        $text = $text -replace '(?m)^".*?powershell\.exe".*?Get-CimInstance.*$', 'call :native domain'
        $text = $text -replace '(?m)^".*?powershell\.exe".*?Get-Service.*$', 'call :native state %WR_TIME_TARGET%'
        # Fail before launch if a real absolute executable survived substitution.
        if ($text -match '(?i)%SystemRoot%\\System32|powershell\.exe|(?m)^\s*(reg|net|sc|sfc|dism|w32tm|winmgmt)\s') {
            throw 'Unexpected system executable in isolated test body.'
        }
        $prefix = "@echo off`r`nsetlocal EnableExtensions DisableDelayedExpansion`r`ncd /d `"$sandbox`"`r`nset `"SystemRoot=$sandbox`"`r`nset `"TEMP=$sandbox`"`r`nset `"PATH=`"`r`n"
        $stub = "`r`n:native`r`n>>calls.txt echo %*`r`n$Stubs`r`nexit /b 90`r`n"
        $path = Join-Path $sandbox 'test.cmd'
        [IO.File]::WriteAllText($path, (($prefix + $text + $stub) -replace '\r?\n', "`r`n"), [Text.Encoding]::ASCII)
        $code = Invoke-BoundedChild $env:ComSpec ('/d /c ""{0}""' -f $path) $sandbox
        return @{ Code = $code; Calls = [IO.File]::ReadAllText((Join-Path $sandbox 'calls.txt')) }
    }
}

AfterAll {
    Remove-Module ResetSafety, StoreSafety, UpdateSafety -Force -ErrorAction SilentlyContinue
}

Describe 'Owned update cache reset' {
    BeforeEach {
        $script:state = @{
            Services = @{ bits='Running'; cryptsvc='Running'; wuauserv='Stopped'; msiserver='Stopped' }
            Modes = @{ bits='demand'; cryptsvc='delayed-auto'; wuauserv='auto'; msiserver='disabled' }
            FailStart = 0; FailStop = ''; Calls = [Collections.Generic.List[string]]::new()
        }
        Set-RescueScriptVariable ResetSafety State $script:state
        Set-RescueCommand ResetSafety Get-CacheStartMode { param($Name) $script:State.Modes[$Name] }
        Set-RescueCommand ResetSafety Set-CacheStartMode {
            param($Name,$Mode)
            if ($Name -eq 'msiserver') { throw 'Pre-disabled Windows Installer must remain untouched' }
            $script:State.Modes[$Name] = $Mode
        }
        Set-RescueCommand ResetSafety Rename-Item {
            param($LiteralPath,$NewName)
            if (@($script:State.Modes.Values | Where-Object { $_ -ne 'disabled' }).Count) {
                throw 'Unprotected cache rename or restore'
            }
            Microsoft.PowerShell.Management\Rename-Item -LiteralPath $LiteralPath -NewName $NewName -ErrorAction Stop
        }
        Set-RescueCommand ResetSafety Get-Service {
            param($Name)
            $s = [pscustomobject]@{ Status = $script:State.Services[$Name]; StartType = 'Manual' }
            $s | Add-Member ScriptMethod Refresh { }
            $s
        }
        Set-RescueCommand ResetSafety Stop-Service {
            param($Name)
            $script:State.Calls.Add("stop:$Name")
            if ($Name -eq $script:State.FailStop) { throw 'stop denied' }
            $script:State.Services[$Name] = 'Stopped'
        }
        Set-RescueCommand ResetSafety Start-Service {
            param($Name)
            $script:State.Calls.Add("start:$Name")
            if ($script:State.Modes[$Name] -eq 'disabled') { throw 'Service started before guard released' }
            if ($Name -eq 'bits' -and $script:State.FailStart -gt 0) { $script:State.FailStart--; throw 'start denied' }
            $script:State.Services[$Name] = 'Running'
        }
        $script:win = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        foreach ($child in 'SoftwareDistribution','System32\catroot2') {
            $null = New-Item -ItemType Directory -Path (Join-Path $script:win $child) -Force
            [IO.File]::WriteAllText((Join-Path $script:win "$child\marker"), $child)
        }
    }

    It 'preserves unrelated BITS jobs and originally stopped services' {
        $text = [IO.File]::ReadAllText((Get-RescueScriptPath reset_windows_update.ps1))
        $text | Should -Not -Match 'Remove-BitsTransfer|qmgr.*\.dat|Stop-Service[^\r\n]*-Force'
        & (Get-Module ResetSafety) { param($Path) Invoke-UpdateCacheReset $Path } $script:win
        $state.Calls -join ',' | Should -Be 'stop:bits,stop:cryptsvc,start:cryptsvc,start:bits'
        @(Get-ChildItem $win -Recurse -Filter '*.old_*').Count | Should -Be 2
    }

    It 'restores owned services after a partial stop without renaming folders' {
        $state.FailStop = 'cryptsvc'
        { & (Get-Module ResetSafety) { param($Path) Invoke-UpdateCacheReset $Path } $script:win } | Should -Throw
        $state.Services.bits | Should -Be 'Running'
        @(Get-ChildItem $win -Recurse -Filter '*.old_*').Count | Should -Be 0
    }

    It 'restores both caches and services after a partial restart' {
        $state.FailStart = 1
        { & (Get-Module ResetSafety) { param($Path) Invoke-UpdateCacheReset $Path } $script:win } | Should -Throw
        foreach ($child in 'SoftwareDistribution','System32\catroot2') {
            [IO.File]::ReadAllText((Join-Path $win "$child\marker")) | Should -Be $child
        }
        @(Get-ChildItem $win -Recurse -Filter '*.old_*').Count | Should -Be 0
        $state.Services.bits | Should -Be 'Running'
        $state.Services.cryptsvc | Should -Be 'Running'
        $state.Services.wuauserv | Should -Be 'Stopped'
        $state.Modes.cryptsvc | Should -Be 'delayed-auto'
        $state.Modes.wuauserv | Should -Be 'auto'
        $state.Modes.msiserver | Should -Be 'disabled'
    }

    It 'restores the first cache if the second backup name is already owned' {
        Set-RescueCommand ResetSafety Get-Date { '20201201_123456' }
        $existing = Join-Path $win 'System32\catroot2.old_20201201_123456'
        $null = New-Item -ItemType Directory -Path $existing
        { & (Get-Module ResetSafety) { param($Path) Invoke-UpdateCacheReset $Path } $script:win } | Should -Throw '*already exists*'
        Test-Path (Join-Path $win SoftwareDistribution) | Should -BeTrue
        Test-Path $existing | Should -BeTrue
        $state.Services.bits | Should -Be 'Running'
        $state.Modes.bits | Should -Be 'demand'
    }

    It 'does not overwrite a recovery record from another run' {
        $dir = [IO.Directory]::CreateDirectory((Join-Path $win 'Logs\WindowsRescue'))
        $path = Join-Path $dir.FullName 'cache-reset-recovery.json'
        [IO.File]::WriteAllText($path, 'existing baseline')
        { & (Get-Module ResetSafety) { param($Path) Invoke-UpdateCacheReset $Path } $script:win } | Should -Throw
        [IO.File]::ReadAllText($path) | Should -Be 'existing baseline'
        $state.Calls.Count | Should -Be 0
    }

    It 'continues the cache reset when Windows Installer startup cannot be changed' {
        $state.Modes.msiserver = 'demand'
        Set-RescueCommand ResetSafety Set-CacheStartMode {
            param($Name, $Mode)
            if ($Name -eq 'msiserver') { return $false }
            $script:State.Modes[$Name] = $Mode
            return $true
        }
        Set-RescueCommand ResetSafety Rename-Item {
            param($LiteralPath, $NewName)
            Microsoft.PowerShell.Management\Rename-Item -LiteralPath $LiteralPath -NewName $NewName -ErrorAction Stop
        }
        & (Get-Module ResetSafety) { param($Path) Invoke-UpdateCacheReset $Path } $script:win
        $state.Modes.msiserver | Should -Be 'demand'
        $state.Modes.bits | Should -Be 'demand'
        @(Get-ChildItem $win -Recurse -Filter '*.old_*').Count | Should -Be 2
    }

    It 'undoes a partially acquired startup guard before touching caches' {
        Set-RescueCommand ResetSafety Set-CacheStartMode {
            param($Name,$Mode)
            if ($Name -eq 'bits' -and $Mode -eq 'disabled') { throw 'guard denied' }
            $script:State.Modes[$Name] = $Mode
        }
        { & (Get-Module ResetSafety) { param($Path) Invoke-UpdateCacheReset $Path } $script:win } | Should -Throw '*guard denied*'
        $state.Modes.wuauserv | Should -Be 'auto'
        $state.Calls.Count | Should -Be 0
    }
}

Describe 'Confirmed Windows and Store update outcomes' {
    It 'rejects a partial, failed or absent install confirmation' {
        $a = @{Title='A'; Result='Installed'}
        $b = @{Title='B'; Result='Downloaded'}
        foreach ($results in @(,@(), @( $a, $b ), @($a, @{Title='B'; Result='Failed'}))) {
            { & (Get-Module UpdateSafety) { param($r) Assert-UpdateInstalled @(@{Title='A'}, @{Title='B'}) $r } $results } | Should -Throw
        }
        { & (Get-Module UpdateSafety) { param($r) Assert-UpdateInstalled @(@{Title='A'}) $r } @($a) } | Should -Not -Throw
    }

    It 'does not reboot on countdown expiry' {
        & (Get-Module UpdateSafety) { Show-RestartCountdown -Seconds 0 } | Should -BeFalse
    }

    It 'fails closed on unreadable input before the countdown expires' {
        $probe = @{ Tried=$false }
        Set-RescueCommand UpdateSafety Read-RestartKey { $probe.Tried = $true; throw 'console detached' }.GetNewClosure()
        & (Get-Module UpdateSafety) { Show-RestartCountdown -Seconds 1 } | Should -BeFalse
        $probe.Tried | Should -BeTrue
    }

    It 'matches mixed update projections without guessing between identically named updates' {
        $byId = @{Identity=@{UpdateID='A'}; Title='Update'}
        $installed = @{Title='Update'; Result='Installed'}
        { & (Get-Module UpdateSafety) { param($u,$r) Assert-UpdateInstalled @($u) @($r) } $byId $installed } | Should -Not -Throw
        { & (Get-Module UpdateSafety) { param($u,$r) Assert-UpdateInstalled @($u, @{Title='Update'; UpdateID='B'}) @($r,$r) } $byId $installed } | Should -Throw '*Ambiguous*'
    }

    It 'reports an existing pending reboot without scheduling one when scan is empty' {
        $source = [IO.File]::ReadAllText((Get-RescueScriptPath update_windows.ps1))
        $entry = $source.Substring($source.IndexOf('$logDir ='))
        $stub = @'
$ErrorActionPreference='Stop'
$env:SystemRoot = (Get-Location).Path
function Write-UpdateLog { }
function Install-WindowsUpdateModule { }
function Start-Transcript { }
function Stop-Transcript { }
function Get-WindowsUpdate { }
function Get-WURebootStatus { $true }
function Restart-Computer { throw 'Unexpected restart' }
function Show-RestartCountdown { throw 'Unexpected countdown' }
'@
        Invoke-StubbedPowerShell ($stub + "`n" + $entry) | Should -Be 3010
    }

    It 'reports a partial installation restart while preserving failure even if querying status fails' {
        $source = [IO.File]::ReadAllText((Get-RescueScriptPath update_windows.ps1))
        $entry = $source.Substring($source.IndexOf('$logDir ='))
        $stub = @'
$ErrorActionPreference='Stop'
$env:SystemRoot = (Get-Location).Path
function Write-UpdateLog { param($Message) Add-Content -LiteralPath 'partial.log' -Value $Message }
function Install-WindowsUpdateModule { }
function Start-Transcript { }
function Stop-Transcript { }
function Get-WindowsUpdate {
    param([switch]$Install)
    if ($Install) {
        @{Title='A';RebootRequired=$true;Result='Installed'}
        @{Title='B';Result='Failed'}
    } else { @{Title='A'}; @{Title='B'} }
}
function Get-WURebootStatus { throw 'status query unavailable' }
function Restart-Computer { exit 91 }
function Show-RestartCountdown { exit 92 }
'@
        $validate = & (Get-Module UpdateSafety) { ${function:Assert-UpdateInstalled}.ToString() }
        $key = & (Get-Module UpdateSafety) { ${function:Get-UpdateRecordKey}.ToString() }
        Invoke-StubbedPowerShell ($stub + "`nfunction Assert-UpdateInstalled { $validate }`nfunction Get-UpdateRecordKey { $key }`n" + $entry) | Should -Be 3010
        $log = [IO.File]::ReadAllText((Join-Path $TestDrive 'partial.log'))
        $log | Should -Match 'Update not confirmed: B'
        $log | Should -Match 'Restart manually'
    }

    It 'skips already-current null Store install items instead of failing WinRT' {
        $text = [IO.File]::ReadAllText((Get-RescueScriptPath update_windows_store.ps1))
        $text | Should -Match '(?s)if \(\$null -eq \$updateResult\) \{[^}]*No update needed or already up-to-date[^}]*continue'
        $text | Should -Not -Match "throw 'No Store install item returned\.'"
        $body = @'
$ErrorActionPreference='Stop'
$UpdatedCount=0; $ErrorCount=0; $requestAttempt=0
$appsToUpdate=@('AlreadyCurrent','NeedsUpdate')
function Await($WinRtTask,$ResultType){ if($script:awaitCalls++ -eq 0){ return $null }; return [pscustomobject]@{ Name='item' } }
function Wait-StoreInstall { param($Item) $script:waited=$Item.Name }
$script:awaitCalls=0; $script:waited=$null
foreach ($app in $appsToUpdate) {
    $requestAttempt++
    $updateResult = $null
    try {
        $updateResult = Await $null $null
        if ($null -eq $updateResult) {
            Write-Host 'No update needed or already up-to-date'
            continue
        }
        Wait-StoreInstall -Item $updateResult
        $UpdatedCount++
    } catch {
        $ErrorCount++
    }
}
if ($ErrorCount) { exit 1 }
if ($UpdatedCount -ne 1 -or $script:waited -ne 'item') { exit 2 }
exit 0
'@
        Invoke-StubbedPowerShell $body | Should -Be 0
    }

    It 'selects the highest usable same-family Store manifest, registering for the invoking user only' {
        $s = @{ Path=$TestDrive; Seen=$null; Reset=$false }
        foreach ($version in '2','3','9') {
            $d = [IO.Directory]::CreateDirectory((Join-Path $TestDrive $version))
            [IO.File]::WriteAllText((Join-Path $d.FullName AppxManifest.xml), '<Package/>')
        }
        Set-RescueCommand StoreSafety Get-AppxPackage {
            param([switch]$AllUsers)
            if (-not $AllUsers) { return @{InstallLocation=(Join-Path $s.Path 'missing')} }
            foreach ($v in '2','3','4','9') {
                @{Version="$v.0"; InstallLocation=(Join-Path $s.Path $v); PackageFamilyName=$(if($v -eq '9'){'Other'}else{'Microsoft.WindowsStore_8wekyb3d8bbwe'})}
            }
        }.GetNewClosure()
        Set-RescueCommand StoreSafety Add-AppxPackage { param($Register) $s.Seen=$Register }.GetNewClosure()
        Set-RescueCommand StoreSafety Start-Process { $s.Reset=$true; @{ExitCode=0} }.GetNewClosure()
        & (Get-Module StoreSafety) { Repair-WindowsStore -Confirm:$false } | Should -BeTrue
        $s.Seen | Should -Be (Join-Path $TestDrive '3\AppxManifest.xml')
        $s.Reset | Should -BeTrue
    }

    It 'explains administrator staging when the affected user cannot enumerate packages' {
        Set-RescueCommand StoreSafety Get-AppxPackage { param([switch]$AllUsers) if ($AllUsers) { throw 'Access denied' } }
        Set-RescueCommand StoreSafety Add-AppxPackage { throw 'unexpected registration' }
        Set-RescueCommand StoreSafety Start-Process { throw 'unexpected reset' }
        { & (Get-Module StoreSafety) { Repair-WindowsStore -Confirm:$false -ErrorAction Stop } } | Should -Throw '*administrator*affected user*'
    }

    It 'attempts the second ready Store task after the first fails' {
        $calls = [Collections.Generic.List[string]]::new()
        Set-RescueCommand StoreSafety Get-ScheduledTask { param($TaskName) @{Name=$TaskName;State='Ready'} }
        Set-RescueCommand StoreSafety Start-ScheduledTask {
            param($InputObject)
            $calls.Add($InputObject.Name)
            if ($InputObject.Name -eq 'StoreAutomaticUpdates') { throw 'task refused' }
        }.GetNewClosure()
        & (Get-Module StoreSafety) { Update-StoreAppLegacy -Confirm:$false } | Should -BeTrue
        $calls -join ',' | Should -Be 'StoreAutomaticUpdates,StoreMaintenance'
    }

    It 'requires terminal completion rather than 100 percent' {
        $item = [pscustomobject]@{ State='Completed' }
        $item | Add-Member ScriptMethod GetCurrentStatus { @{InstallState=$this.State; PercentComplete=100} }
        { & (Get-Module StoreSafety) { param($i) Wait-StoreInstall $i 1 } $item } | Should -Not -Throw
        foreach ($s in 'Error','Canceled','Installing') {
            $item.State = $s
            { & (Get-Module StoreSafety) { param($i) Wait-StoreInstall $i 1 } $item } | Should -Throw
        }
    }

    It 'treats a failed WinGet result object as failure, not pipeline output' {
        Set-RescueCommand StoreSafety Get-Module { $true }
        Set-RescueCommand StoreSafety Import-Module { }
        Set-RescueCommand StoreSafety Get-WinGetPackage { [pscustomobject]@{Name='A'; IsUpdateAvailable=$true} }
        Set-RescueCommand StoreSafety Update-WinGetPackage { [pscustomobject]@{ Status='InstallError'; InstallerErrorCode=17 } }
        { & (Get-Module StoreSafety) { Update-StoreAppViaWinGet -Confirm:$false } } | Should -Throw '*1 package*'
    }

    It 'propagates elevated child status and rejects launch failures without UAC' {
        $body = [IO.File]::ReadAllText((Get-RescueScriptPath 'ps\Request-ProcessElevation.ps1'))
        $prelude = @'
$env:SCRIPT_PATH='C:\safe & checked\update.cmd'
$env:SCRIPT_ARGS='/includedrivers'
'@
        $stub = @'
function Start-Process {
    param($FilePath,$Verb,$ArgumentList,[switch]$Wait,[switch]$PassThru)
    if (-not $Wait -or -not $PassThru -or $Verb -ne 'RunAs' -or $ArgumentList -ne '/d /v:off /s /c ""C:\safe & checked\update.cmd" /includedrivers"') { throw 'Incorrect launch' }
    @{ExitCode=3010}
}
'@
        Invoke-StubbedPowerShell ($prelude, $stub, $body -join "`n") | Should -Be 3010
        Invoke-StubbedPowerShell ($prelude, 'function Start-Process { throw "UAC declined" }', $body -join "`n") | Should -Be 1
        Invoke-StubbedPowerShell ($prelude, 'function Start-Process { throw [ComponentModel.Win32Exception]::new(1223) }', $body -join "`n") | Should -Be 1223
    }

    It 'returns the WinGet native status and fails a broken log destination' {
        $body = [IO.File]::ReadAllText((Get-RescueScriptPath 'ps\Invoke-WingetUpgradeAll.ps1'))
        $stub = 'function winget.exe { "mock output"; $global:LASTEXITCODE = -1978335189 }'
        Invoke-StubbedPowerShell ('$env:WINGET_LOG="winget.log"', $stub, $body -join "`n") | Should -Be -1978335189
        Invoke-StubbedPowerShell ('$env:WINGET_LOG="absent\winget.log"', $stub, $body -join "`n") | Should -Be 1
    }

    It 'maps a Store family name to the WinGet package id' {
        & (Get-Module StoreSafety) { Get-StorePackageIdFromFamily -PackageFamilyName 'Microsoft.Winget.Source_8wekyb3d8bbwe' } |
            Should -Be 'Microsoft.Winget.Source'
        & (Get-Module StoreSafety) { Get-StorePackageIdFromFamily -PackageFamilyName 'Other.Package' } |
            Should -Be 'Other.Package'
    }

    It 'matches only the requested Store family in a WinGet listing' {
        $family = 'Microsoft.Winget.Source_8wekyb3d8bbwe'
        $id = 'Microsoft.Winget.Source'
        & (Get-Module StoreSafety) {
            param($Family, $Id)
            Test-WinGetPackageMatchesFamily -Package ([pscustomobject]@{ Id = 'MSIX\Microsoft.Winget.Source_2026.1224.1003.56_neutral__8wekyb3d8bbwe' }) -PackageFamilyName $Family -PackageId $Id
        } $family $id | Should -BeTrue
        & (Get-Module StoreSafety) {
            param($Family, $Id)
            Test-WinGetPackageMatchesFamily -Package ([pscustomobject]@{ Id = 'ARP\User\X64\Microsoft.WindowsAppRuntime.2_Microsoft.Winget.Source_8wekyb3d8bbwe' }) -PackageFamilyName $Family -PackageId $Id
        } $family $id | Should -BeFalse
    }

    It 'treats a current WinGet listing as a recovered Store package' {
        Set-RescueCommand StoreSafety Import-WinGetClient { }
        Set-RescueCommand StoreSafety Get-WinGetPackage {
            [pscustomobject]@{ Id = 'Microsoft.Winget.Source'; Name = 'Windows Package Manager Source'; IsUpdateAvailable = $false }
        }
        Set-RescueCommand StoreSafety Update-WinGetPackage { throw 'current packages must not be installed again' }
        & (Get-Module StoreSafety) { Update-OneStorePackageViaWinGet -PackageFamilyName 'Microsoft.Winget.Source_8wekyb3d8bbwe' } |
            Should -BeTrue
    }

    It 'does not retry a partially attempted or canceled WinRT operation' {
        Set-RescueCommand StoreSafety Get-AppxPackage { @{Version='1'} }
        Set-RescueCommand StoreSafety Update-StoreAppViaWinRT { throw [OperationCanceledException]::new('canceled') }
        Set-RescueCommand StoreSafety Update-StoreAppViaWinGet { $script:retried = $true }
        Set-RescueCommand StoreSafety Update-StoreAppLegacy { $script:retried = $true }
        & (Get-Module StoreSafety) { Update-StoreApp -Confirm:$false } | Should -BeFalse
        & (Get-Module StoreSafety) { [bool]$script:retried } | Should -BeFalse
    }

    It 'returns failure to the batch caller when Store repair or updates fail' {
        $text = [IO.File]::ReadAllText((Get-RescueScriptPath update_windows_store.ps1))
        $body = $text.Substring($text.IndexOf('# Main script execution'))
        $stub = 'function Start-Sleep {}; function Test-WindowsStoreHealth { $true }; function Repair-WindowsStore { $false }; function Update-StoreApp { $true }'
        Invoke-StubbedPowerShell ($stub + "`n" + $body) | Should -Be 1
        $stub = 'function Start-Sleep {}; function Test-WindowsStoreHealth { $false }; function Repair-WindowsStore { throw "unexpected" }; function Update-StoreApp { $false }'
        Invoke-StubbedPowerShell ($stub + "`n" + $body) | Should -Be 1
    }
}

Describe 'Native repair flows with inert commands' {
    It 'forwards only a sole driver option and preserves the 3010 child result' {
        $source = [IO.File]::ReadAllText((Join-Path $script:root 'update_windows.cmd'))
        $text = $source.Substring(0,$source.IndexOf("`n:run`r"))
        $text = $text -replace '(?m)^fltmc .*$', 'call :denied'
        $text = $text -replace '(?m)^net session .*$', 'call :denied'
        $text = $text -replace '(?m)^".*?powershell\.exe".*$', 'call :child'
        $text = $text.Replace('cd /d "%SystemRoot%\System32" || exit /b 1','set "PATH="')
        if ($text -match '(?im)^(fltmc|net |".*?\.exe")') { throw 'Unexpected command in launcher fixture' }
        $stub = @'
:run
exit /b 87
:extract
exit /b 88
:denied
exit /b 5
:child
>args.txt echo drivers=%WINDOWSRESCUE_INCLUDE_DRIVERS%:%SCRIPT_ARGS%
exit /b 3010
'@
        $path = Join-Path $TestDrive 'update-wrapper.cmd'
        [IO.File]::WriteAllText($path,(($text + "`n" + $stub) -replace '\r?\n', "`r`n"),[Text.Encoding]::ASCII)
        foreach ($case in @(@('','drivers=0:'),@('/includedrivers','drivers=1:/includedrivers'))) {
            Invoke-RescueTestProcess $env:ComSpec ('/d /c ""{0}" {1}"' -f $path,$case[0]) $TestDrive @{ERRORLEVEL='7';WINDOWSRESCUE_EXTRACT=''} | Should -Be 3010
            [IO.File]::ReadAllText((Join-Path $TestDrive 'args.txt')).Trim() | Should -Be $case[1]
        }
        foreach ($bad in '""','/includedrivers "" /other','/help /other') {
            Invoke-RescueTestProcess $env:ComSpec ('/d /c ""{0}" {1}"' -f $path,$bad) $TestDrive @{WINDOWSRESCUE_EXTRACT=''} | Should -Be 1
        }
    }

    It 'retries a WinGet log collision and ignores an inherited ERRORLEVEL variable' {
        $source = [IO.File]::ReadAllText((Join-Path $script:root 'update_windows_programs.cmd'))
        $text = $source.Replace('cd /d "%SystemRoot%\System32" || exit /b 1','set "PATH="')
        $text = $text -replace '(?m)^fltmc .*$', 'call :denied'
        $text = $text -replace '(?m)^net session .*$', 'call :denied'
        $text = $text -replace '(?m)^winget.exe .*$', 'call :ok'
        $text = $text -replace '(?m)^for /f .*$', 'set "STAMP=test"'
        $text = $text -replace '(?m)^".*?powershell\.exe".*$', 'call :winget_stub'
        $text = $text -replace '(?m)^timeout .*$', 'exit /b 0'
        $text = $text.Replace('md "%WR_RUN%" 2>nul', 'call :reserve "%WR_RUN%"')
        if ($text -match '(?im)^(fltmc|net |winget\.exe|".*?\.exe")') { throw 'Unexpected command in WinGet fixture' }
        $stub = @'
:denied
exit /b 5
:ok
exit /b 0
:winget_stub
>>"%WINGET_LOG%" echo owned
exit /b 17
:reserve
md "%~1" || exit /b 1
if exist occupied.txt exit /b 0
>"%~1\winget.log" echo untouched
>occupied.txt echo reserved
exit /b 1
'@
        $dir = [IO.Directory]::CreateDirectory((Join-Path $TestDrive 'winget-wrapper'))
        $path = Join-Path $dir.FullName 'programs.cmd'
        [IO.File]::WriteAllText($path,(($text + "`n" + $stub) -replace '\r?\n', "`r`n"),[Text.Encoding]::ASCII)
        Invoke-RescueTestProcess $env:ComSpec ('/d /c ""{0}""' -f $path) $dir.FullName @{ERRORLEVEL='7';LOCALAPPDATA=$dir.FullName} | Should -Be 17
        $contents = @(Get-ChildItem $dir.FullName -Recurse -Filter winget.log | ForEach-Object { [IO.File]::ReadAllText($_.FullName).Trim() })
        $contents.Count | Should -Be 2
        $contents | Should -Contain 'untouched'
        $contents | Should -Contain 'owned'
    }
    It 'does not salvage or reset WMI after access denied' {
        $r = Invoke-IsolatedBatch repair_wmi 'exit /b 5'
        $r.Code | Should -Be 5
        $r.Calls.Trim() | Should -Be 'wmi /verifyrepository'
    }

    It 'requires reset consent after verified WMI corruption persists' {
        $r = Invoke-IsolatedBatch repair_wmi "if `"%1`"==`"choice`" exit /b 2`nexit /b 1358"
        $r.Code | Should -Not -Be 0
        $r.Calls | Should -Match '/salvagerepository'
        $r.Calls | Should -Not -Match '/resetrepository'
    }

    It 'does not service non-repairable images or trust text on failed scans' {
        foreach ($body in @("echo The component store is not repairable.`nexit /b 0", "echo The component store is repairable.`nexit /b 5")) {
            $r = Invoke-IsolatedBatch repair_windows $body
            $r.Code | Should -Be $(if ($body -match 'exit /b 5') { 5 } else { 1 })
            $r.Calls | Should -Not -Match '/RestoreHealth|/StartComponentCleanup|sfc '
        }
    }

    It 'propagates DISM restart-required without further mutation' {
        $r = Invoke-IsolatedBatch repair_windows "if /I `"%4`"==`"/RestoreHealth`" exit /b 3010`necho The component store is repairable.`nexit /b 0"
        $r.Code | Should -Be 3010
        $r.Calls | Should -Not -Match '/StartComponentCleanup|sfc '
    }

    It 'never changes manual peers if domain discovery fails' {
        $r = Invoke-IsolatedBatch repair_time_service @'
if "%1"=="domain" exit /b 1
if exist visit exit /b 5
type nul >visit
exit /b 4
'@
        $r.Code | Should -Be 1
        $r.Calls | Should -Not -Match 'w32tm|state '
    }

    It 'refuses a rebuild after an ambiguous stop and recovers missing registration on retry' {
        $common = @'
if "%1 %2"=="choice /C" if "%3"=="YN" exit /b 1
if "%1"=="choice" if exist visit exit /b 5
if "%1"=="choice" type nul >visit
if "%1"=="choice" exit /b 3
'@
        $r = Invoke-IsolatedBatch repair_time_service ($common + "`nexit /b 1")
        $r.Code | Should -Be 1
        $r.Calls | Should -Not -Match '/unregister|/register'
        $r = Invoke-IsolatedBatch repair_time_service ($common + "`nif `"%1 %2`"==`"state Stopped`" exit /b 3`nexit /b 0")
        $r.Code | Should -Be 0
        $r.Calls | Should -Match '/register'
        $r.Calls | Should -Not -Match '/unregister'
    }
}
