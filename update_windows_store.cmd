@echo off
rem Purpose: update Microsoft Store apps.

setlocal EnableExtensions DisableDelayedExpansion
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" || exit /b 1
if defined WINDOWSRESCUE_EXTRACT goto :extract

:run
set "WR_DIR=%TEMP%\wr_%RANDOM%_%RANDOM%"
md "%WR_DIR%" || exit /b 1
set "WR_PS1=%WR_DIR%\run.ps1"
call :write_ps1
if errorlevel 1 goto :failed_write
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -File "%WR_PS1%"
set "RC=%ERRORLEVEL%"
goto :cleanup

:failed_write
set "RC=1"

:cleanup
if exist "%WR_PS1%" del /f /q "%WR_PS1%"
rd "%WR_DIR%" || exit /b 1
exit /b %RC%

:extract
rem The extraction gate requires this caller-supplied path.
rem LINT:IGNORE E006
set "WR_PS1=%WINDOWSRESCUE_EXTRACT%"
goto :write_ps1

rem Write the embedded PowerShell script to WR_PS1 and return its write status.
:write_ps1
(
echo(# Update Microsoft Store apps. WinRT is tried first. WinGet is a fallback
echo(# and does not repair the package manager or change repository trust.
echo(^<#
echo(.SYNOPSIS
echo(    Windows Store Apps Update Script with Modern Methods
echo(.DESCRIPTION
echo(    Updates packages for the current user, using WinRT or Microsoft.WinGet.Client.
echo(    Scheduling a background task is not evidence that the packages were updated.
echo(#^>
echo(
echo(# Function to update Windows Store apps using modern methods
echo(function Update-StoreApp {
echo(    [CmdletBinding^(SupportsShouldProcess^)]
echo(    [OutputType^([bool]^)]
echo(    param^(^)
echo(    if ^(-not $PSCmdlet.ShouldProcess^(^"Windows Store Apps^", ^"Update^"^)^) {
echo(        return $false
echo(    }
echo(
echo(    Write-Host ^"`nUpdating Windows Store apps using modern methods...^" -ForegroundColor Cyan
echo(
echo(    try {
echo(        # Get the Windows Store app to verify it exists
echo(        Write-Host ^"Verifying Windows Store availability...^" -ForegroundColor Gray
echo(        $StoreApp = Get-AppxPackage -Name ^"Microsoft.WindowsStore^" -ErrorAction SilentlyContinue
echo(        if ^(-not $StoreApp^) {
echo(            Write-Host ^"Windows Store app not found. Cannot proceed with updates.^" -ForegroundColor Yellow
echo(            return $false
echo(        }
echo(
echo(        Write-Host ^"Windows Store found ^(Version: $^($StoreApp.Version^)^)^" -ForegroundColor Green
echo(
echo(        $UpdateSuccess = $false
echo(
echo(        # Method 1: WinRT AppInstallManager is the Store update.
echo(        Write-Host ^"`nAttempting Method 1: WinRT API approach...^" -ForegroundColor Cyan
echo(        if ^(Update-StoreAppViaWinRT^) {
echo(            $UpdateSuccess = $true
echo(            Write-Host ^"Method 1 ^(WinRT API^) completed successfully!^" -ForegroundColor Green
echo(        } else {
echo(            Write-Host ^"Method 1 ^(WinRT API^) failed or unavailable, trying WinGet...^" -ForegroundColor Yellow
echo(        }
echo(
echo(        # Method 2: WinGet lists Store packages. It does not repair the package manager.
echo(        if ^(-not $UpdateSuccess^) {
echo(            Write-Host ^"`nAttempting Method 2: WinGet approach...^" -ForegroundColor Cyan
echo(            if ^(Update-StoreAppViaWinGet^) {
echo(                $UpdateSuccess = $true
echo(                Write-Host ^"Method 2 ^(WinGet^) completed successfully!^" -ForegroundColor Green
echo(            } else {
echo(                Write-Host ^"Method 2 ^(WinGet^) failed or unavailable, trying legacy methods...^" -ForegroundColor Yellow
echo(            }
echo(        }
echo(
echo(        # Method 3: Legacy scheduled tasks.
echo(        if ^(-not $UpdateSuccess^) {
echo(            Write-Host ^"`nAttempting Method 3: Legacy approaches...^" -ForegroundColor Cyan
echo(            [void]^(Update-StoreAppLegacy^)
echo(        }
echo(
echo(        if ^($UpdateSuccess^) {
echo(            Write-Host ^"`nStore app update process completed successfully!^" -ForegroundColor Green
echo(        } else {
echo(            Write-Host ^"`nStore app update process completed with warnings. Some methods may have failed.^" -ForegroundColor Yellow
echo(        }
echo(
echo(        Write-Host ^"Note: Store app updates may continue processing in the background.^" -ForegroundColor Cyan
echo(        return $UpdateSuccess
echo(    }
echo(    catch {
echo(        Write-Warning ^"Failed to update Store apps: $_^"
echo(        return $false
echo(    }
echo(}
echo(
echo(function Import-WinGetClient {
echo(    [CmdletBinding^(^)]
echo(    param^(^)
echo(    $winGetModule = Get-Module -ListAvailable -Name 'Microsoft.WinGet.Client' -ErrorAction SilentlyContinue
echo(    if ^(-not $winGetModule^) {
echo(        Write-Host 'Installing Microsoft.WinGet.Client module...' -ForegroundColor Gray
echo(        Install-Module -Name Microsoft.WinGet.Client -Repository PSGallery -Force -AllowClobber -Scope CurrentUser -ErrorAction Stop
echo(    }
echo(    else {
echo(        Write-Host 'Microsoft.WinGet.Client module found, importing...' -ForegroundColor Gray
echo(    }
echo(    Import-Module -Name Microsoft.WinGet.Client -ErrorAction Stop
echo(}
echo(
echo(function Get-StorePackageIdFromFamily {
echo(    [CmdletBinding^(^)]
echo(    [OutputType^([string]^)]
echo(    param^([Parameter^(Mandatory^)][string]$PackageFamilyName^)
echo(    $publisherSuffix = '_8wekyb3d8bbwe'
echo(    if ^($PackageFamilyName.EndsWith^($publisherSuffix, [StringComparison]::OrdinalIgnoreCase^)^) {
echo(        return $PackageFamilyName.Substring^(0, $PackageFamilyName.Length - $publisherSuffix.Length^)
echo(    }
echo(    return $PackageFamilyName
echo(}
echo(
echo(function Test-WinGetPackageMatchesFamily {
echo(    [CmdletBinding^(^)]
echo(    [OutputType^([bool]^)]
echo(    param^(
echo(        [Parameter^(Mandatory^)]$Package,
echo(        [Parameter^(Mandatory^)][string]$PackageFamilyName,
echo(        [Parameter^(Mandatory^)][string]$PackageId
echo(    ^)
echo(    $id = [string]$Package.Id
echo(    if ^([string]::IsNullOrWhiteSpace^($id^)^) { return $false }
echo(    if ^($id -eq $PackageId -or $id -eq $PackageFamilyName^) { return $true }
echo(    if ^(-not $id.StartsWith^('MSIX\', [StringComparison]::OrdinalIgnoreCase^)^) { return $false }
echo(    $rest = $id.Substring^(5^)
echo(    if ^($rest.Equals^($PackageFamilyName, [StringComparison]::OrdinalIgnoreCase^)^) { return $true }
echo(    if ^($rest.StartsWith^($PackageFamilyName + '_', [StringComparison]::OrdinalIgnoreCase^)^) { return $true }
echo(    if ^($rest.StartsWith^($PackageId + '_', [StringComparison]::OrdinalIgnoreCase^)^) { return $true }
echo(    return $false
echo(}
echo(
echo(function Update-OneStorePackageViaWinGet {
echo(    [CmdletBinding^(^)]
echo(    [OutputType^([bool]^)]
echo(    param^([Parameter^(Mandatory^)][string]$PackageFamilyName^)
echo(    try {
echo(        Import-WinGetClient
echo(        $packageId = Get-StorePackageIdFromFamily -PackageFamilyName $PackageFamilyName
echo(        Write-Host ^(^"  Trying WinGet for {0} ^({1}^)^" -f $PackageFamilyName, $packageId^) -ForegroundColor Gray
echo(        $packages = @^(Get-WinGetPackage -Source msstore -ErrorAction Stop ^| Where-Object {
echo(                Test-WinGetPackageMatchesFamily -Package $_ -PackageFamilyName $PackageFamilyName -PackageId $packageId
echo(            }^)
echo(        if ^($packages.Count -eq 0^) {
echo(            Write-Host ^(^"  WinGet did not list {0}^" -f $PackageFamilyName^) -ForegroundColor Yellow
echo(            return $false
echo(        }
echo(        foreach ^($package in $packages^) {
echo(            if ^(-not $package.IsUpdateAvailable^) {
echo(                Write-Host ^(^"  WinGet reports {0} is current^" -f $package.Name^) -ForegroundColor Green
echo(                continue
echo(            }
echo(            Write-Host ^(^"  Updating {0} with WinGet^" -f $package.Name^) -ForegroundColor Gray
echo(            $result = Update-WinGetPackage -PSCatalogPackage $package -ErrorAction Stop
echo(            if ^($result.Status -match 'Cancel'^) {
echo(                throw [OperationCanceledException]::new^(^"Canceled: $^($package.Name^)^"^)
echo(            }
echo(            if ^($result.Status -ne 'Ok'^) {
echo(                throw ^"Install status: $^($result.Status^); installer code: $^($result.InstallerErrorCode^)^"
echo(            }
echo(            Write-Host ^(^"  Updated {0} with WinGet^" -f $package.Name^) -ForegroundColor Green
echo(        }
echo(        return $true
echo(    }
echo(    catch [OperationCanceledException] { throw }
echo(    catch {
echo(        Write-Host ^(^"  WinGet fallback failed for {0}: {1}^" -f $PackageFamilyName, $_.Exception.Message^) -ForegroundColor Yellow
echo(        return $false
echo(    }
echo(}
echo(
echo(# Function to update Store apps using modern WinGet approach
echo(function Update-StoreAppViaWinGet {
echo(    [CmdletBinding^(SupportsShouldProcess^)]
echo(    [OutputType^([bool]^)]
echo(    param^(^)
echo(    if ^(-not $PSCmdlet.ShouldProcess^(^"Windows Store Apps via WinGet^", ^"Update^"^)^) {
echo(        return $false
echo(    }
echo(
echo(    Write-Host ^"Updating Store apps with WinGet. The package manager is not repaired or replaced.^" -ForegroundColor Gray
echo(
echo(    try {
echo(        Import-WinGetClient
echo(
echo(        # Update Store apps via WinGet
echo(        Write-Host ^"Updating Microsoft Store apps via WinGet...^" -ForegroundColor Gray
echo(
echo(        # Get list of Store apps that can be updated
echo(        $AvailableUpdates = @^(Get-WinGetPackage -Source msstore -ErrorAction Stop ^| Where-Object IsUpdateAvailable^)
echo(
echo(        $UpdatedCount = 0
echo(        $ErrorCount = 0
echo(
echo(        if ^($AvailableUpdates.Count -gt 0^) {
echo(            Write-Host ^"Found $^($AvailableUpdates.Count^) Store app updates available^" -ForegroundColor White
echo(
echo(            foreach ^($Package in $AvailableUpdates^) {
echo(                try {
echo(                    Write-Host ^"Updating: $^($Package.Name^)^" -ForegroundColor Gray
echo(                    $result = Update-WinGetPackage -PSCatalogPackage $Package -ErrorAction Stop
echo(                    if ^($result.Status -match 'Cancel'^) { throw [OperationCanceledException]::new^(^"Canceled: $^($Package.Name^)^"^) }
echo(                    if ^($result.Status -ne 'Ok'^) { throw ^"Install status: $^($result.Status^); installer code: $^($result.InstallerErrorCode^)^" }
echo(                    Write-Host ^"Updated: $^($Package.Name^)^" -ForegroundColor Green
echo(                    $UpdatedCount++
echo(                }
echo(                catch [OperationCanceledException] { throw }
echo(                catch {
echo(                    Write-Host ^"Failed to update $^($Package.Name^): $^($_.Exception.Message^)^" -ForegroundColor Yellow
echo(                    $ErrorCount++
echo(                }
echo(            }
echo(            Write-Host ^"WinGet packages updated: $UpdatedCount; failed: $ErrorCount.^"
echo(        } else {
echo(            Write-Host ^"No Store app updates available via WinGet^" -ForegroundColor Green
echo(            return $true
echo(        }
echo(
echo(        if ^($ErrorCount^) { throw ^"WinGet failed for $ErrorCount package^(s^).^" }
echo(        return $true
echo(    }
echo(    catch {
echo(        if ^($AvailableUpdates.Count -gt 0^) { throw }
echo(        Write-Host ^"WinGet method failed: $^($_.Exception.Message^)^" -ForegroundColor Yellow
echo(        return $false
echo(    }
echo(}
echo(
echo(function Wait-StoreInstall {
echo(    param^([Parameter^(Mandatory^)]$Item, [int]$MaxChecks = 101^)
echo(    for ^($i = 0; $i -lt $MaxChecks; $i++^) {
echo(        $status = $Item.GetCurrentStatus^(^)
echo(        if ^($null -eq $status^) { throw 'Store update status unavailable.' }
echo(        switch ^([string]$status.InstallState^) {
echo(            'Completed' { return }
echo(            'Canceled' { throw [OperationCanceledException]::new^('Store update canceled.'^) }
echo(            'Error' { throw ^"Store install error: $^($status.ErrorCode^)^" }
echo(        }
echo(        if ^($i %% 10 -eq 0^) { Write-Host ^"  $^($status.InstallState^): $^($status.PercentComplete^)%%^" }
echo(        if ^($i + 1 -lt $MaxChecks^) { Start-Sleep -Seconds 3 }
echo(    }
echo(    throw 'Store update timed out; it may continue in the background.'
echo(}
echo(
echo(# Function to update Store apps using WinRT API approach ^(improved direct method^)
echo(function Update-StoreAppViaWinRT {
echo(    [CmdletBinding^(SupportsShouldProcess^)]
echo(    [OutputType^([bool]^)]
echo(    param^(^)
echo(    if ^(-not $PSCmdlet.ShouldProcess^(^"Windows Store Apps via WinRT^", ^"Update^"^)^) {
echo(        return $false
echo(    }
echo(
echo(    Write-Host ^"Attempting direct WinRT API approach with AppInstallManager...^" -ForegroundColor Gray
echo(
echo(    try {
echo(        # Check if we're running PowerShell 5.1 ^(required for WinRT APIs^)
echo(        if ^($PSVersionTable.PSVersion.Major -ne 5^) {
echo(            Write-Host ^"WinRT API method requires PowerShell 5.1, current version is $^($PSVersionTable.PSVersion^)^" -ForegroundColor Yellow
echo(            return $false
echo(        }
echo(
echo(        # Set up WinRT async support
echo(        Write-Host ^"Setting up WinRT async operations...^" -ForegroundColor Gray
echo(        Add-Type -AssemblyName System.Runtime.WindowsRuntime
echo(        $asTaskMethods = [System.WindowsRuntimeSystemExtensions].GetMethods^(^) ^| Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters^(^).Count -eq 1 -and $_.GetParameters^(^)[0].ParameterType.Name -eq 'IAsyncOperation`1' }
echo(        if ^(-not $asTaskMethods -or $asTaskMethods.Count -eq 0^) {
echo(            Write-Host ^"WinRT async support unavailable on this system^" -ForegroundColor Yellow
echo(            return $false
echo(        }
echo(        $asTaskGeneric = $asTaskMethods[0]
echo(
echo(        function Await^($WinRtTask, $ResultType^) {
echo(            $asTask = $asTaskGeneric.MakeGenericMethod^($ResultType^)
echo(            $netTask = $asTask.Invoke^($null, @^($WinRtTask^)^)
rem LINT:IGNORE S019
echo(            if ^(-not $netTask.Wait^(300000^)^) { throw 'Timed out awaiting Store request; it may still be running.' }
echo(            $netTask.Result
echo(        }
echo(
echo(        # Initialize AppInstallManager
echo(        Write-Host ^"Enabling Windows.ApplicationModel.Store.Preview.InstallControl.AppInstallManager WinRT type...^" -ForegroundColor Gray
echo(        [Windows.ApplicationModel.Store.Preview.InstallControl.AppInstallManager,Windows.ApplicationModel.Store.Preview,ContentType=WindowsRuntime] ^| Out-Null
echo(        $appManager = New-Object -TypeName Windows.ApplicationModel.Store.Preview.InstallControl.AppInstallManager
echo(
echo(        # Discover all installed Store apps dynamically
echo(        Write-Host ^"Discovering installed Windows Store apps...^" -ForegroundColor Gray
echo(        $StoreApps = @^(Get-AppxPackage -ErrorAction Stop ^| Where-Object {
echo(            $_.SignatureKind -eq ^"Store^" -and
echo(            $null -ne $_.PackageFamilyName -and
echo(            $_.InstallLocation -like ^"*WindowsApps*^"
echo(        }^)
echo(
echo(        if ^($StoreApps.Count -eq 0^) {
echo(            Write-Host ^"No Windows Store apps found to update^" -ForegroundColor Yellow
echo(            return $false
echo(        }
echo(
echo(        # Extract PackageFamilyNames for updates
echo(        $appsToUpdate = @^(^)
echo(
echo(        # Prioritize critical apps first ^(DesktopAppInstaller/WinGet and Store itself^)
echo(        $PriorityApps = @^(
echo(            ^"Microsoft.DesktopAppInstaller_8wekyb3d8bbwe^",
echo(            ^"Microsoft.WindowsStore_8wekyb3d8bbwe^"
echo(        ^)
echo(
echo(        # Add priority apps first if they exist
echo(        foreach ^($PriorityApp in $PriorityApps^) {
echo(            if ^($StoreApps ^| Where-Object { $_.PackageFamilyName -eq $PriorityApp }^) {
echo(                $appsToUpdate += $PriorityApp
echo(            }
echo(        }
echo(
echo(        # Add all other Store apps
echo(        foreach ^($App in $StoreApps^) {
echo(            if ^($App.PackageFamilyName -notin $PriorityApps^) {
echo(                $appsToUpdate += $App.PackageFamilyName
echo(            }
echo(        }
echo(
echo(        $UpdatedCount = 0
echo(        $ErrorCount = 0
echo(
echo(        Write-Host ^"Found $^($StoreApps.Count^) Windows Store apps to check for updates^" -ForegroundColor White
echo(        Write-Host ^"Attempting to update all discovered Store apps...^" -ForegroundColor White
echo(
echo(        $requestAttempt = 0
echo(        foreach ^($app in $appsToUpdate^) {
echo(            $requestAttempt++
echo(            $updateResult = $null
echo(            try {
echo(                Write-Host ^"`nRequesting update for: $app^" -ForegroundColor Gray
echo(                $updateOp = $appManager.UpdateAppByPackageFamilyNameAsync^($app^)
echo(                $updateResult = Await $updateOp ^([Windows.ApplicationModel.Store.Preview.InstallControl.AppInstallItem]^)
echo(
echo(                if ^($null -eq $updateResult^) {
echo(                    # Already-current apps return no install item; that is not a failure.
echo(                    Write-Host ^"  No update needed or already up-to-date^" -ForegroundColor Green
echo(                    continue
echo(                }
echo(
echo(                Wait-StoreInstall -Item $updateResult
echo(                $UpdatedCount++
echo(            }
echo(            catch [OperationCanceledException] { throw }
echo(            catch {
echo(                $cause = $_.Exception.GetBaseException^(^)
echo(                if ^($cause -is [OperationCanceledException] -or $cause.HResult -eq -2147023673^) { throw }
echo(                # Access denied or not implemented on the very first request:
echo(                # no install item was queued, so the fallback can run safely.
echo(                if ^($requestAttempt -eq 1 -and $null -eq $updateResult -and $cause.HResult -in @^(-2147024891, -2147467263^)^) {
echo(                    Write-Warning ^"WinRT update API unavailable: $^($cause.Message^)^"
echo(                    return $false
echo(                }
echo(                Write-Host ^"  Unexpected error: $^($cause.Message^)^" -ForegroundColor Yellow
echo(                # A missing Store file can still be updated by WinGet when no install item was queued.
echo(                if ^($null -eq $updateResult -and ^(Update-OneStorePackageViaWinGet -PackageFamilyName $app^)^) {
echo(                    Write-Host ^"  WinGet recovered the failed WinRT request for $app^" -ForegroundColor Green
echo(                    continue
echo(                }
echo(                $ErrorCount++
echo(            }
echo(        }
echo(
echo(        Write-Host ^"`nWinRT API update summary:^" -ForegroundColor White
echo(        Write-Host ^"  Total apps checked: $^($appsToUpdate.Count^)^" -ForegroundColor White
echo(        Write-Host ^"  Apps updated: $UpdatedCount^" -ForegroundColor Green
echo(        if ^($ErrorCount -gt 0^) {
echo(            Write-Host ^"  Apps with errors: $ErrorCount^" -ForegroundColor Yellow
echo(        }
echo(        if ^($ErrorCount^) { throw ^"WinRT failed for $ErrorCount package^(s^).^" }
echo(        return $true
echo(    }
echo(    catch {
echo(        if ^($appsToUpdate.Count -gt 0^) { throw }
echo(        Write-Host ^"WinRT API method failed: $^($_.Exception.Message^)^" -ForegroundColor Yellow
echo(        return $false
echo(    }
echo(}
echo(
echo(# Function to update Store apps using legacy methods ^(fallback^)
echo(function Update-StoreAppLegacy {
echo(    [CmdletBinding^(SupportsShouldProcess^)]
echo(    [OutputType^([bool]^)]
echo(    param^(^)
echo(    if ^(-not $PSCmdlet.ShouldProcess^(^"Windows Store Apps via Legacy Methods^", ^"Update^"^)^) {
echo(        return $false
echo(    }
echo(
echo(    Write-Host ^"Using legacy update methods as final fallback...^" -ForegroundColor Gray
echo(
echo(    try {
echo(        $TasksStarted = 0
echo(
echo(        # Trigger Store background update tasks
echo(        Write-Host ^"Triggering Store background update tasks...^" -ForegroundColor Gray
echo(        try {
echo(            $KnownStoreTasks = @^(
echo(                ^"Microsoft\Windows\Store\StoreAutomaticUpdates^",
echo(                ^"Microsoft\Windows\Store\StoreMaintenance^"
echo(            ^)
echo(            foreach ^($TaskPath in $KnownStoreTasks^) {
echo(                $Task = Get-ScheduledTask -TaskPath ^('\' + ^(Split-Path $TaskPath -Parent^) + '\'^) -TaskName ^(Split-Path $TaskPath -Leaf^) -ErrorAction SilentlyContinue
echo(                if ^($Task -and $Task.State -eq ^"Ready^"^) {
echo(                    try {
echo(                        Start-ScheduledTask -InputObject $Task -ErrorAction Stop
echo(                        Write-Host ^"Started task: $TaskPath^" -ForegroundColor Gray
echo(                        $TasksStarted++
echo(                    }
echo(                    catch { Write-Warning ^"Could not start ${TaskPath}: $_^" }
echo(                }
echo(            }
echo(            if ^($TasksStarted -gt 0^) {
echo(                Write-Host ^"Store background tasks triggered^" -ForegroundColor Green
echo(            } else {
echo(                Write-Host ^"No Store background tasks were available to start^" -ForegroundColor Yellow
echo(            }
echo(        }
echo(        catch {
echo(            Write-Host ^"Could not trigger Store background tasks: $^($_.Exception.Message^)^" -ForegroundColor Yellow
echo(        }
echo(
echo(        return ^($TasksStarted -gt 0^)
echo(    }
echo(    catch {
echo(        Write-Host ^"Legacy methods failed: $^($_.Exception.Message^)^" -ForegroundColor Yellow
echo(        return $false
echo(    }
echo(}
echo(
echo(# Function to diagnose Windows Store issues ^(improved accuracy^)
echo(function Test-WindowsStoreHealth {
echo(    Write-Host ^"`nDiagnosing Windows Store health...^" -ForegroundColor Cyan
echo(
echo(    $IssuesFound = 0
echo(    $CriticalIssuesFound = 0
echo(
echo(    try {
echo(        # Check 1: Verify Store app package exists and is properly registered
echo(        Write-Host ^"Checking Windows Store app package...^" -ForegroundColor Gray
echo(        $StoreApp = Get-AppxPackage -Name ^"Microsoft.WindowsStore^" -ErrorAction SilentlyContinue
echo(        if ^(-not $StoreApp^) {
echo(            Write-Host ^"Windows Store app package not found^" -ForegroundColor Red
echo(            $CriticalIssuesFound++
echo(        } elseif ^($StoreApp.Status -ne ^"Ok^"^) {
echo(            Write-Host ^"Windows Store app package status: $^($StoreApp.Status^)^" -ForegroundColor Yellow
echo(            $IssuesFound++
echo(        } else {
echo(            Write-Host ^"Windows Store app package healthy ^(Version: $^($StoreApp.Version^), Status: $^($StoreApp.Status^)^)^" -ForegroundColor Green
echo(        }
echo(
echo(        # Check 2: Verify Store app can be launched ^(better than COM test^)
echo(        Write-Host ^"Testing Store app accessibility...^" -ForegroundColor Gray
echo(        try {
echo(            # Test if Store app manifest is accessible ^(more relevant than Shell COM^)
echo(            $StoreManifestPath = ^"$^($StoreApp.InstallLocation^)\AppxManifest.xml^"
echo(            if ^($StoreApp -and ^(Test-Path $StoreManifestPath -ErrorAction SilentlyContinue^)^) {
echo(                Write-Host ^"Store app manifest accessible^" -ForegroundColor Green
echo(            } else {
echo(                Write-Host ^"Store app manifest not accessible^" -ForegroundColor Yellow
echo(                $IssuesFound++
echo(            }
echo(        }
echo(        catch {
echo(            Write-Host ^"Store app accessibility check failed: $^($_.Exception.Message^)^" -ForegroundColor Yellow
echo(            $IssuesFound++
echo(        }
echo(
echo(        # Check 3: Verify critical Store services ^(improved logic for on-demand services^)
echo(        Write-Host ^"Checking Windows Store services...^" -ForegroundColor Gray
echo(        $StoreServices = @^(
echo(            @{Name=^"AppXSvc^"; DisplayName=^"AppX Deployment Service^"; Critical=$false},
echo(            @{Name=^"ClipSVC^"; DisplayName=^"Client License Service^"; Critical=$false}
echo(        ^)
echo(
echo(        foreach ^($ServiceInfo in $StoreServices^) {
echo(            $Service = Get-Service -Name $ServiceInfo.Name -ErrorAction SilentlyContinue
echo(            if ^(-not $Service^) {
echo(                Write-Host ^"$^($ServiceInfo.DisplayName^) ^($^($ServiceInfo.Name^)^) service not found^" -ForegroundColor Red
echo(                if ^($ServiceInfo.Critical^) { $CriticalIssuesFound++ }
echo(                else { $IssuesFound++ }
echo(            } elseif ^($Service.StartType -eq ^"Disabled^"^) {
echo(                Write-Host ^"$^($ServiceInfo.DisplayName^) service is disabled^" -ForegroundColor Red
echo(                if ^($ServiceInfo.Critical^) { $CriticalIssuesFound++ }
echo(                else { $IssuesFound++ }
echo(            } elseif ^($Service.Status -eq ^"Running^"^) {
echo(                Write-Host ^"$^($ServiceInfo.DisplayName^) service is running^" -ForegroundColor Green
echo(            } elseif ^($Service.StartType -eq ^"Manual^" -or $Service.StartType -eq ^"Automatic^"^) {
echo(                Write-Host ^"$^($ServiceInfo.DisplayName^) service is available ^(Start: $^($Service.StartType^), Status: $^($Service.Status^)^)^" -ForegroundColor Green
echo(            } else {
echo(                Write-Host ^"$^($ServiceInfo.DisplayName^) service issue ^(Start: $^($Service.StartType^), Status: $^($Service.Status^)^)^" -ForegroundColor Yellow
echo(                $IssuesFound++
echo(            }
echo(        }
echo(
echo(        # Check 4: Test Store cache directory
echo(        Write-Host ^"Checking Store cache directory...^" -ForegroundColor Gray
echo(        $StoreCachePath = ^"$env:LOCALAPPDATA\Packages\Microsoft.WindowsStore_8wekyb3d8bbwe^"
echo(        if ^(Test-Path $StoreCachePath -ErrorAction SilentlyContinue^) {
echo(            Write-Host ^"Store cache directory exists^" -ForegroundColor Green
echo(        } else {
echo(            Write-Host ^"Store cache directory missing^" -ForegroundColor Yellow
echo(            $IssuesFound++
echo(        }
echo(
echo(        # Only report issues if critical problems found, or if multiple minor issues detected
echo(        if ^($CriticalIssuesFound -gt 0^) {
echo(            Write-Host ^"`nCritical Store issues detected - repair recommended^" -ForegroundColor Red
echo(            return $true
echo(        } elseif ^($IssuesFound -gt 1^) {
echo(            Write-Host ^"`nMultiple minor Store issues detected - repair may help^" -ForegroundColor Yellow
echo(            return $true
echo(        } else {
echo(            Write-Host ^"`nStore health check: No significant issues detected^" -ForegroundColor Green
echo(            return $false
echo(        }
echo(    }
echo(    catch {
echo(        Write-Host ^"Error during Store health check: $_^" -ForegroundColor Yellow
echo(        throw
echo(    }
echo(}
echo(
echo(# Function to repair Windows Store ^(only runs if issues detected^)
echo(function Repair-WindowsStore {
echo(    [CmdletBinding^(SupportsShouldProcess^)]
echo(    [OutputType^([bool]^)]
echo(    param^(^)
echo(    if ^(-not $PSCmdlet.ShouldProcess^(^"Windows Store^", ^"Repair^"^)^) {
echo(        return $false
echo(    }
echo(
echo(    Write-Host ^"`nRepairing Windows Store components...^" -ForegroundColor Cyan
echo(
echo(    try {
echo(        # Re-register Windows Store
echo(        Write-Host ^"Re-registering Windows Store...^" -ForegroundColor Gray
echo(        $store = Get-AppxPackage -Name Microsoft.WindowsStore -ErrorAction Stop
echo(        $manifest = $null
echo(        if ^($store.InstallLocation^) {
echo(            $candidate = Join-Path $store.InstallLocation 'AppxManifest.xml'
echo(            if ^(Test-Path -LiteralPath $candidate -PathType Leaf^) { $manifest = $candidate }
echo(        }
echo(        if ^(-not $manifest^) {
echo(            # Locate an installed payload, but register it only for the invoking user.
echo(            try { $candidates = Get-AppxPackage -AllUsers -Name Microsoft.WindowsStore -PackageTypeFilter Main -ErrorAction Stop }
echo(            catch { throw ^"Cannot inspect staged Store packages: $_. Have an administrator verify or provision the Store package for this device, then rerun as the affected user.^" }
echo(            foreach ^($package in ^($candidates ^| Where-Object { $_.InstallLocation -and $_.PackageFamilyName -eq 'Microsoft.WindowsStore_8wekyb3d8bbwe' } ^| Sort-Object { [version]$_.Version } -Descending^)^) {
echo(                $candidate = Join-Path $package.InstallLocation 'AppxManifest.xml'
echo(                if ^(Test-Path -LiteralPath $candidate -PathType Leaf^) { $manifest = $candidate; break }
echo(            }
echo(        }
echo(        if ^(-not $manifest^) { throw 'No usable Store manifest. Have an administrator provision the Store package on this device, then rerun as the affected user.' }
echo(        Add-AppxPackage -Register $manifest -DisableDevelopmentMode -ErrorAction Stop
echo(        Write-Host ^"Windows Store re-registration completed.^" -ForegroundColor Green
echo(
echo(        # Reset Windows Store data
echo(        Write-Host ^"Resetting Windows Store data...^" -ForegroundColor Gray
echo(        $reset = Start-Process ^(Join-Path ^([Environment]::SystemDirectory^) 'wsreset.exe'^) -NoNewWindow -Wait -PassThru -ErrorAction Stop
echo(        if ^($reset.ExitCode -ne 0^) { throw ^"wsreset exit code: $^($reset.ExitCode^)^" }
echo(
echo(        return $true
echo(    }
echo(    catch {
echo(        Write-Error ^"Failed to repair Windows Store: $_^"
echo(        return $false
echo(    }
echo(}
echo(
echo(# Main script execution
echo(Write-Host ^"Windows Store Apps Update Script Starting...^" -ForegroundColor Green
echo(Write-Host ^"Time: $^(Get-Date^)^" -ForegroundColor Gray
echo(
echo(try {
echo(    $UpdateSuccess = $true
echo(    $RepairPerformed = $false
echo(
echo(    # Step 1: Diagnose Windows Store health
echo(    Write-Host -Object ^(^"`n^" + ^"=^" * 70^) -ForegroundColor Cyan
echo(    Write-Host ^"  STEP 1: DIAGNOSING WINDOWS STORE^" -ForegroundColor Cyan
echo(    Write-Host -Object ^(^"=^" * 70^) -ForegroundColor Cyan
echo(
echo(    $StoreIssuesFound = Test-WindowsStoreHealth
echo(
echo(    if ^($StoreIssuesFound^) {
echo(        Write-Host ^"`nIssues detected. Proceeding with Store repair...^" -ForegroundColor Yellow
echo(        Write-Host -Object ^(^"`n^" + ^"=^" * 70^) -ForegroundColor Yellow
echo(        Write-Host ^"  REPAIR: FIXING STORE COMPONENTS^" -ForegroundColor Yellow
echo(        Write-Host -Object ^(^"=^" * 70^) -ForegroundColor Yellow
echo(
echo(        if ^(-not ^(Repair-WindowsStore^)^) {
echo(            $UpdateSuccess = $false
echo(        } else {
echo(            $RepairPerformed = $true
echo(        }
echo(    } else {
echo(        Write-Host ^"`nWindows Store appears healthy. No repair needed.^" -ForegroundColor Green
echo(    }
echo(
echo(    # Step 2: Update Store apps using modern methods
echo(    Write-Host -Object ^(^"`n^" + ^"=^" * 70^) -ForegroundColor Cyan
echo(    Write-Host ^"  STEP 2: UPDATING STORE APPS ^(MODERN METHODS^)^" -ForegroundColor Cyan
echo(    Write-Host -Object ^(^"=^" * 70^) -ForegroundColor Cyan
echo(
echo(    Write-Host ^"Available update methods:^" -ForegroundColor White
echo(    Write-Host ^"  1. Direct WinRT APIs ^(AppInstallManager^) - Primary method^" -ForegroundColor White
echo(    Write-Host ^"  2. WinGet ^(Microsoft.WinGet.Client^) - Fallback, without repairing WinGet^" -ForegroundColor White
echo(    Write-Host ^"  3. Store background tasks - completion must be verified manually^" -ForegroundColor White
echo(
echo(    if ^(-not ^(Update-StoreApp^)^) {
echo(        $UpdateSuccess = $false
echo(    }
echo(
echo(    # Final results
echo(    Write-Host -Object ^(^"`n^" + ^"=^" * 70^) -ForegroundColor Green
echo(    if ^($UpdateSuccess^) {
echo(        Write-Host ^"  ALL UPDATES COMPLETED SUCCESSFULLY!^" -ForegroundColor Green
echo(    } else {
echo(        Write-Host ^"  UPDATES COMPLETED WITH SOME WARNINGS^" -ForegroundColor Yellow
echo(    }
echo(    Write-Host -Object ^(^"=^" * 70^) -ForegroundColor Green
echo(
echo(    Write-Host ^"`nUpdate Summary:^" -ForegroundColor White
echo(    if ^($RepairPerformed^) {
echo(        Write-Host ^"- Windows Store: Issues detected and repaired^" -ForegroundColor White
echo(    } elseif ^(-not $StoreIssuesFound^) {
echo(        Write-Host ^"- Windows Store: Health check passed, no repair needed^" -ForegroundColor White
echo(    } else {
echo(        Write-Host ^"- Windows Store: Repair failed^" -ForegroundColor Yellow
echo(    }
echo(    Write-Host ^"- Store Apps: Modern update methods attempted with fallbacks^" -ForegroundColor White
echo(    Write-Host ^"  * Direct WinRT API method ^(AppInstallManager^)^" -ForegroundColor Gray
echo(    Write-Host ^"  * WinGet method, without repairing the package manager^" -ForegroundColor Gray
echo(    Write-Host ^"  * Store scheduled tasks^" -ForegroundColor Gray
echo(
echo(    Write-Host ^"`nNote: Some Store app updates may continue in the background.^" -ForegroundColor Cyan
echo(    Write-Host ^"You can check the Microsoft Store 'Downloads and updates' page for progress.^" -ForegroundColor Cyan
echo(    Write-Host ^"`nFor best results on future runs:^" -ForegroundColor White
echo(    Write-Host ^"- Use PowerShell 5.1 for WinRT API support^" -ForegroundColor Gray
echo(    Write-Host ^"- Ensure internet connectivity for WinGet module downloads^" -ForegroundColor Gray
echo(
echo(    Write-Host ^"`nExiting in 10 seconds...^" -ForegroundColor Gray
echo(    Start-Sleep -Seconds 10
echo(
echo(} catch {
echo(    Write-Error ^"An error occurred during the update process: $_^"
echo(    Write-Host ^"`nYou may want to run Windows Store updates manually or try again later.^" -ForegroundColor Yellow
echo(    Write-Host ^"`nExiting in 10 seconds...^" -ForegroundColor Gray
echo(    Start-Sleep -Seconds 10
echo(    exit 1
echo(}
echo(
echo(if ^(-not $UpdateSuccess^) { exit 1 }
echo(exit 0
) > "%WR_PS1%"
if errorlevel 1 exit /b 1
if not exist "%WR_PS1%" exit /b 1
exit /b 0
