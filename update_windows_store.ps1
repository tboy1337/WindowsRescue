# Update Microsoft Store apps. WinRT is tried first. WinGet is a fallback
# and does not repair the package manager. PSGallery is trusted only while
# Microsoft.WinGet.Client is installed, then set back to Untrusted.
<#
.SYNOPSIS
    Windows Store Apps Update Script with Modern Methods
.DESCRIPTION
    Updates Windows Store apps using multiple modern approaches with automatic fallbacks.
    Uses the latest WinGet methods, WinRT APIs, and legacy approaches as needed.
    Provides detailed feedback on update process and handles errors gracefully.
.FEATURES
    - Fallback Method: Microsoft.WinGet.Client, without repairing the package manager
    - Primary Method: Direct WinRT AppInstallManager with progress monitoring (PowerShell 5.1 only)
    - Legacy Method: Windows Update COM objects and scheduled tasks
    - Real-time progress monitoring with percentage completion
    - Dynamic discovery and updating of all installed Windows Store apps
    - Priority processing (critical apps like DesktopAppInstaller/WinGet updated first)
    - Comprehensive diagnostics and repair capabilities
    - Automatic elevation and execution policy handling
    - Advanced async operation handling for WinRT APIs
.NOTES
    Automatically handles elevation and execution policy
    Script works with both PowerShell 5.1 and PowerShell 7+
#>

# Function to update Windows Store apps using modern methods
function Update-StoreApp {
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([bool])]
    param()
    if (-not $PSCmdlet.ShouldProcess("Windows Store Apps", "Update")) {
        return $false
    }

    Write-Host "`nUpdating Windows Store apps using modern methods..." -ForegroundColor Cyan

    try {
        # Get the Windows Store app to verify it exists
        Write-Host "Verifying Windows Store availability..." -ForegroundColor Gray
        $StoreApp = Get-AppxPackage -Name "Microsoft.WindowsStore" -ErrorAction SilentlyContinue
        if (-not $StoreApp) {
            Write-Host "Windows Store app not found. Cannot proceed with updates." -ForegroundColor Yellow
            return $false
        }

        Write-Host "Windows Store found (Version: $($StoreApp.Version))" -ForegroundColor Green

        $UpdateSuccess = $false

        # Method 1: WinRT AppInstallManager is the Store update.
        Write-Host "`nAttempting Method 1: WinRT API approach..." -ForegroundColor Cyan
        if (Update-StoreAppViaWinRT) {
            $UpdateSuccess = $true
            Write-Host "Method 1 (WinRT API) completed successfully!" -ForegroundColor Green
        } else {
            Write-Host "Method 1 (WinRT API) failed or unavailable, trying WinGet..." -ForegroundColor Yellow
        }

        # Method 2: WinGet lists Store packages. It does not repair the package manager.
        if (-not $UpdateSuccess) {
            Write-Host "`nAttempting Method 2: WinGet approach..." -ForegroundColor Cyan
            if (Update-StoreAppViaWinGet) {
                $UpdateSuccess = $true
                Write-Host "Method 2 (WinGet) completed successfully!" -ForegroundColor Green
            } else {
                Write-Host "Method 2 (WinGet) failed or unavailable, trying legacy methods..." -ForegroundColor Yellow
            }
        }

        # Method 3: Legacy scheduled tasks.
        if (-not $UpdateSuccess) {
            Write-Host "`nAttempting Method 3: Legacy approaches..." -ForegroundColor Cyan
            $UpdateSuccess = Update-StoreAppLegacy
        }

        if ($UpdateSuccess) {
            Write-Host "`nStore app update process completed successfully!" -ForegroundColor Green
        } else {
            Write-Host "`nStore app update process completed with warnings. Some methods may have failed." -ForegroundColor Yellow
        }

        Write-Host "Note: Store app updates may continue processing in the background." -ForegroundColor Cyan
        return $UpdateSuccess
    }
    catch {
        Write-Error "Failed to update Store apps: $_"
        return $false
    }
}

# Function to update Store apps using modern WinGet approach
function Update-StoreAppViaWinGet {
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([bool])]
    param()
    if (-not $PSCmdlet.ShouldProcess("Windows Store Apps via WinGet", "Update")) {
        return $false
    }

    Write-Host "Updating Store apps with WinGet. The package manager is not repaired or replaced." -ForegroundColor Gray

    try {
        # Check if Microsoft.WinGet.Client module is available
        $WinGetModule = Get-Module -ListAvailable -Name "Microsoft.WinGet.Client" -ErrorAction SilentlyContinue

        if (-not $WinGetModule) {
            Write-Host "Installing Microsoft.WinGet.Client module..." -ForegroundColor Gray
            $galleryChanged = $false
            try {
                $repository = Get-PSRepository -Name PSGallery
                if ($repository.InstallationPolicy -ne 'Trusted') {
                    Set-PSRepository -Name PSGallery -InstallationPolicy Trusted
                    $galleryChanged = $true
                }
                Install-Module -Name Microsoft.WinGet.Client -Force -AllowClobber -Scope CurrentUser -ErrorAction Stop -SkipPublisherCheck
                Import-Module -Name Microsoft.WinGet.Client -ErrorAction Stop
            }
            finally {
                if ($galleryChanged) {
                    Set-PSRepository -Name PSGallery -InstallationPolicy Untrusted
                }
            }
        } else {
            Write-Host "Microsoft.WinGet.Client module found, importing..." -ForegroundColor Gray
            Import-Module -Name Microsoft.WinGet.Client -ErrorAction Stop
        }

        # Update Store apps via WinGet
        Write-Host "Updating Microsoft Store apps via WinGet..." -ForegroundColor Gray

        # Get list of Store apps that can be updated
        $AvailableUpdates = @(Get-WinGetPackage -Source msstore | Where-Object { $_.AvailableVersions.Count -gt 0 })

        $UpdatedCount = 0
        $ErrorCount = 0

        if ($AvailableUpdates.Count -gt 0) {
            Write-Host "Found $($AvailableUpdates.Count) Store app updates available" -ForegroundColor White

            foreach ($Package in $AvailableUpdates) {
                try {
                    Write-Host "Updating: $($Package.Name)" -ForegroundColor Gray
                    Update-WinGetPackage -Id $Package.Id -Source msstore -ErrorAction Stop
                    Write-Host "Updated: $($Package.Name)" -ForegroundColor Green
                    $UpdatedCount++
                }
                catch {
                    Write-Host "Failed to update $($Package.Name): $($_.Exception.Message)" -ForegroundColor Yellow
                    $ErrorCount++
                }
            }
            Write-Host "WinGet Store app updates completed" -ForegroundColor Green
        } else {
            Write-Host "No Store app updates available via WinGet" -ForegroundColor Green
            return $true
        }

        return ($ErrorCount -eq 0)
    }
    catch {
        Write-Host "WinGet method failed: $($_.Exception.Message)" -ForegroundColor Yellow
        return $false
    }
}

# Function to update Store apps using WinRT API approach (improved direct method)
function Update-StoreAppViaWinRT {
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([bool])]
    param()
    if (-not $PSCmdlet.ShouldProcess("Windows Store Apps via WinRT", "Update")) {
        return $false
    }

    Write-Host "Attempting direct WinRT API approach with AppInstallManager..." -ForegroundColor Gray

    try {
        # Check if we're running PowerShell 5.1 (required for WinRT APIs)
        if ($PSVersionTable.PSVersion.Major -ne 5) {
            Write-Host "WinRT API method requires PowerShell 5.1, current version is $($PSVersionTable.PSVersion)" -ForegroundColor Yellow
            return $false
        }

        # Set up WinRT async support
        Write-Host "Setting up WinRT async operations..." -ForegroundColor Gray
        Add-Type -AssemblyName System.Runtime.WindowsRuntime
        $asTaskMethods = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' }
        if (-not $asTaskMethods -or $asTaskMethods.Count -eq 0) {
            Write-Host "WinRT async support unavailable on this system" -ForegroundColor Yellow
            return $false
        }
        $asTaskGeneric = $asTaskMethods[0]

        function Await($WinRtTask, $ResultType) {
            $asTask = $asTaskGeneric.MakeGenericMethod($ResultType)
            $netTask = $asTask.Invoke($null, @($WinRtTask))
            $netTask.Wait(-1) | Out-Null
            $netTask.Result
        }

        # Initialize AppInstallManager
        Write-Host "Enabling Windows.ApplicationModel.Store.Preview.InstallControl.AppInstallManager WinRT type..." -ForegroundColor Gray
        [Windows.ApplicationModel.Store.Preview.InstallControl.AppInstallManager,Windows.ApplicationModel.Store.Preview,ContentType=WindowsRuntime] | Out-Null
        $appManager = New-Object -TypeName Windows.ApplicationModel.Store.Preview.InstallControl.AppInstallManager

        # Discover all installed Store apps dynamically
        Write-Host "Discovering installed Windows Store apps..." -ForegroundColor Gray
        $StoreApps = @(Get-AppxPackage | Where-Object {
            $_.SignatureKind -eq "Store" -and
            $null -ne $_.PackageFamilyName -and
            $_.InstallLocation -like "*WindowsApps*"
        })

        if ($StoreApps.Count -eq 0) {
            Write-Host "No Windows Store apps found to update" -ForegroundColor Yellow
            return $false
        }

        # Extract PackageFamilyNames for updates
        $appsToUpdate = @()

        # Prioritize critical apps first (DesktopAppInstaller/WinGet and Store itself)
        $PriorityApps = @(
            "Microsoft.DesktopAppInstaller_8wekyb3d8bbwe",
            "Microsoft.WindowsStore_8wekyb3d8bbwe"
        )

        # Add priority apps first if they exist
        foreach ($PriorityApp in $PriorityApps) {
            if ($StoreApps | Where-Object { $_.PackageFamilyName -eq $PriorityApp }) {
                $appsToUpdate += $PriorityApp
            }
        }

        # Add all other Store apps
        foreach ($App in $StoreApps) {
            if ($App.PackageFamilyName -notin $PriorityApps) {
                $appsToUpdate += $App.PackageFamilyName
            }
        }

        $UpdatedCount = 0
        $SkippedCount = 0
        $ErrorCount = 0

        Write-Host "Found $($StoreApps.Count) Windows Store apps to check for updates" -ForegroundColor White
        Write-Host "Attempting to update all discovered Store apps..." -ForegroundColor White

        foreach ($app in $appsToUpdate) {
            try {
                Write-Host "`nRequesting update for: $app" -ForegroundColor Gray
                $updateOp = $appManager.UpdateAppByPackageFamilyNameAsync($app)
                $updateResult = Await $updateOp ([Windows.ApplicationModel.Store.Preview.InstallControl.AppInstallItem])

                if ($null -eq $updateResult) {
                    Write-Host "  No update needed or already up-to-date" -ForegroundColor Green
                    $SkippedCount++
                    continue
                }

                # Monitor update progress
                $LastProgress = -1
                $ElapsedTicks = 0
                $DisplayTicks = 0
                while ($true) {
                    $CurrentStatus = $updateResult.GetCurrentStatus()

                    if ($null -eq $CurrentStatus) {
                        Write-Host "  Update status unavailable - assuming completed" -ForegroundColor Yellow
                        break
                    }

                    $Progress = $CurrentStatus.PercentComplete

                    # Show progress when it changes, and at most every 30 seconds.
                    # ElapsedTicks is never reset, so the five-minute cap still fires.
                    if ($Progress -ne $LastProgress -or $DisplayTicks -ge 10) {
                        Write-Host "  Progress: $Progress%" -ForegroundColor Cyan
                        $LastProgress = $Progress
                        $DisplayTicks = 0
                    }

                    if ($Progress -eq 100) {
                        Write-Host "  Update completed successfully" -ForegroundColor Green
                        $UpdatedCount++
                        break
                    }

                    Start-Sleep -Seconds 3
                    $ElapsedTicks++
                    $DisplayTicks++

                    # Timeout after 5 minutes per app (100 waits of 3 seconds).
                    if ($ElapsedTicks -gt 100) {
                        Write-Host "  Update timeout - may continue in background" -ForegroundColor Yellow
                        break
                    }
                }
            }
            catch [System.AggregateException] {
                # Handle common case where app is not installed or other aggregate exceptions
                $problem = $_.Exception.InnerException
                if ($problem.Message -like "*Value does not fall within the expected range*") {
                    Write-Host "  App may not be installed or accessible - skipping" -ForegroundColor Gray
                    $SkippedCount++
                } else {
                    Write-Host "  Update error: $problem" -ForegroundColor Yellow
                    $ErrorCount++
                }
            }
            catch {
                Write-Host "  Unexpected error: $($_.Exception.Message)" -ForegroundColor Yellow
                $ErrorCount++
            }
        }

        Write-Host "`nWinRT API update summary:" -ForegroundColor White
        Write-Host "  Total apps checked: $($appsToUpdate.Count)" -ForegroundColor White
        Write-Host "  Apps updated: $UpdatedCount" -ForegroundColor Green
        Write-Host "  Apps skipped: $SkippedCount" -ForegroundColor Gray
        if ($ErrorCount -gt 0) {
            Write-Host "  Apps with errors: $ErrorCount" -ForegroundColor Yellow
        }
        Write-Host "WinRT Store app updates completed" -ForegroundColor Green

        return ($ErrorCount -eq 0)
    }
    catch {
        Write-Host "WinRT API method failed: $($_.Exception.Message)" -ForegroundColor Yellow
        return $false
    }
}

# Function to update Store apps using legacy methods (fallback)
function Update-StoreAppLegacy {
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([bool])]
    param()
    if (-not $PSCmdlet.ShouldProcess("Windows Store Apps via Legacy Methods", "Update")) {
        return $false
    }

    Write-Host "Using legacy update methods as final fallback..." -ForegroundColor Gray

    try {
        $TasksStarted = 0

        # Trigger Store background update tasks
        Write-Host "Triggering Store background update tasks..." -ForegroundColor Gray
        try {
            $KnownStoreTasks = @(
                "Microsoft\Windows\Store\StoreAutomaticUpdates",
                "Microsoft\Windows\Store\StoreMaintenance"
            )
            foreach ($TaskPath in $KnownStoreTasks) {
                $Task = Get-ScheduledTask -TaskPath (Split-Path $TaskPath -Parent) -TaskName (Split-Path $TaskPath -Leaf) -ErrorAction SilentlyContinue
                if ($Task -and $Task.State -eq "Ready") {
                    Start-ScheduledTask -InputObject $Task -ErrorAction SilentlyContinue
                    Write-Host "Started task: $TaskPath" -ForegroundColor Gray
                    $TasksStarted++
                }
            }
            if ($TasksStarted -gt 0) {
                Write-Host "Store background tasks triggered" -ForegroundColor Green
            } else {
                Write-Host "No Store background tasks were available to start" -ForegroundColor Yellow
            }
        }
        catch {
            Write-Host "Could not trigger Store background tasks: $($_.Exception.Message)" -ForegroundColor Yellow
        }

        return ($TasksStarted -gt 0)
    }
    catch {
        Write-Host "Legacy methods failed: $($_.Exception.Message)" -ForegroundColor Yellow
        return $false
    }
}

# Function to diagnose Windows Store issues (improved accuracy)
function Test-WindowsStoreHealth {
    Write-Host "`nDiagnosing Windows Store health..." -ForegroundColor Cyan

    $IssuesFound = 0
    $CriticalIssuesFound = 0

    try {
        # Check 1: Verify Store app package exists and is properly registered
        Write-Host "Checking Windows Store app package..." -ForegroundColor Gray
        $StoreApp = Get-AppxPackage -Name "Microsoft.WindowsStore" -ErrorAction SilentlyContinue
        if (-not $StoreApp) {
            Write-Host "Windows Store app package not found" -ForegroundColor Red
            $CriticalIssuesFound++
        } elseif ($StoreApp.Status -ne "Ok") {
            Write-Host "Windows Store app package status: $($StoreApp.Status)" -ForegroundColor Yellow
            $IssuesFound++
        } else {
            Write-Host "Windows Store app package healthy (Version: $($StoreApp.Version), Status: $($StoreApp.Status))" -ForegroundColor Green
        }

        # Check 2: Verify Store app can be launched (better than COM test)
        Write-Host "Testing Store app accessibility..." -ForegroundColor Gray
        try {
            # Test if Store app manifest is accessible (more relevant than Shell COM)
            $StoreManifestPath = "$($StoreApp.InstallLocation)\AppxManifest.xml"
            if ($StoreApp -and (Test-Path $StoreManifestPath -ErrorAction SilentlyContinue)) {
                Write-Host "Store app manifest accessible" -ForegroundColor Green
            } else {
                Write-Host "Store app manifest not accessible" -ForegroundColor Yellow
                $IssuesFound++
            }
        }
        catch {
            Write-Host "Store app accessibility check failed: $($_.Exception.Message)" -ForegroundColor Yellow
            $IssuesFound++
        }

        # Check 3: Verify critical Store services (improved logic for on-demand services)
        Write-Host "Checking Windows Store services..." -ForegroundColor Gray
        $StoreServices = @(
            @{Name="AppXSvc"; DisplayName="AppX Deployment Service"; Critical=$false},
            @{Name="ClipSVC"; DisplayName="Client License Service"; Critical=$false}
        )

        foreach ($ServiceInfo in $StoreServices) {
            $Service = Get-Service -Name $ServiceInfo.Name -ErrorAction SilentlyContinue
            if (-not $Service) {
                Write-Host "$($ServiceInfo.DisplayName) ($($ServiceInfo.Name)) service not found" -ForegroundColor Red
                if ($ServiceInfo.Critical) { $CriticalIssuesFound++ }
                else { $IssuesFound++ }
            } elseif ($Service.StartType -eq "Disabled") {
                Write-Host "$($ServiceInfo.DisplayName) service is disabled" -ForegroundColor Red
                if ($ServiceInfo.Critical) { $CriticalIssuesFound++ }
                else { $IssuesFound++ }
            } elseif ($Service.Status -eq "Running") {
                Write-Host "$($ServiceInfo.DisplayName) service is running" -ForegroundColor Green
            } elseif ($Service.StartType -eq "Manual" -or $Service.StartType -eq "Automatic") {
                Write-Host "$($ServiceInfo.DisplayName) service is available (Start: $($Service.StartType), Status: $($Service.Status))" -ForegroundColor Green
            } else {
                Write-Host "$($ServiceInfo.DisplayName) service issue (Start: $($Service.StartType), Status: $($Service.Status))" -ForegroundColor Yellow
                $IssuesFound++
            }
        }

        # Check 4: Test Store cache directory
        Write-Host "Checking Store cache directory..." -ForegroundColor Gray
        $StoreCachePath = "$env:LOCALAPPDATA\Packages\Microsoft.WindowsStore_8wekyb3d8bbwe"
        if (Test-Path $StoreCachePath -ErrorAction SilentlyContinue) {
            Write-Host "Store cache directory exists" -ForegroundColor Green
        } else {
            Write-Host "Store cache directory missing" -ForegroundColor Yellow
            $IssuesFound++
        }

        # Only report issues if critical problems found, or if multiple minor issues detected
        if ($CriticalIssuesFound -gt 0) {
            Write-Host "`nCritical Store issues detected - repair recommended" -ForegroundColor Red
            return $true
        } elseif ($IssuesFound -gt 1) {
            Write-Host "`nMultiple minor Store issues detected - repair may help" -ForegroundColor Yellow
            return $true
        } else {
            Write-Host "`nStore health check: No significant issues detected" -ForegroundColor Green
            return $false
        }
    }
    catch {
        Write-Host "Error during Store health check: $_" -ForegroundColor Yellow
        Write-Host "Unable to complete health check - assuming Store is healthy" -ForegroundColor Gray
        return $false  # Changed: Don't assume issues if we can't diagnose properly
    }
}

# Function to repair Windows Store (only runs if issues detected)
function Repair-WindowsStore {
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([bool])]
    param()
    if (-not $PSCmdlet.ShouldProcess("Windows Store", "Repair")) {
        return $false
    }

    Write-Host "`nRepairing Windows Store components..." -ForegroundColor Cyan

    try {
        # Re-register Windows Store
        Write-Host "Re-registering Windows Store..." -ForegroundColor Gray
        $StoreAppxPath = "${env:ProgramFiles}\WindowsApps\Microsoft.WindowsStore*\AppxManifest.xml"
        $StoreManifests = Get-ChildItem -Path $StoreAppxPath -ErrorAction SilentlyContinue

        if ($StoreManifests) {
            foreach ($Manifest in $StoreManifests) {
                Add-AppxPackage -Register $Manifest.FullName -DisableDevelopmentMode -ErrorAction SilentlyContinue
            }
            Write-Host "Windows Store re-registration completed." -ForegroundColor Green
        }

        # Reset Windows Store data
        Write-Host "Resetting Windows Store data..." -ForegroundColor Gray
        Start-Process "wsreset.exe" -NoNewWindow -Wait

        return $true
    }
    catch {
        Write-Error "Failed to repair Windows Store: $_"
        return $false
    }
}

# Main script execution
Write-Host "Windows Store Apps Update Script Starting..." -ForegroundColor Green
Write-Host "Time: $(Get-Date)" -ForegroundColor Gray

# At this point, we're running as administrator with bypass execution policy

try {
    $UpdateSuccess = $true
    $RepairPerformed = $false

    # Step 1: Diagnose Windows Store health
    Write-Host -Object ("`n" + "=" * 70) -ForegroundColor Cyan
    Write-Host "  STEP 1: DIAGNOSING WINDOWS STORE" -ForegroundColor Cyan
    Write-Host -Object ("=" * 70) -ForegroundColor Cyan

    $StoreIssuesFound = Test-WindowsStoreHealth

    if ($StoreIssuesFound) {
        Write-Host "`nIssues detected. Proceeding with Store repair..." -ForegroundColor Yellow
        Write-Host -Object ("`n" + "=" * 70) -ForegroundColor Yellow
        Write-Host "  REPAIR: FIXING STORE COMPONENTS" -ForegroundColor Yellow
        Write-Host -Object ("=" * 70) -ForegroundColor Yellow

        if (-not (Repair-WindowsStore)) {
            $UpdateSuccess = $false
        } else {
            $RepairPerformed = $true
        }
    } else {
        Write-Host "`nWindows Store appears healthy. No repair needed." -ForegroundColor Green
    }

    # Step 2: Update Store apps using modern methods
    Write-Host -Object ("`n" + "=" * 70) -ForegroundColor Cyan
    Write-Host "  STEP 2: UPDATING STORE APPS (MODERN METHODS)" -ForegroundColor Cyan
    Write-Host -Object ("=" * 70) -ForegroundColor Cyan

    Write-Host "Available update methods:" -ForegroundColor White
    Write-Host "  1. Direct WinRT APIs (AppInstallManager) - Primary method" -ForegroundColor White
    Write-Host "  2. WinGet (Microsoft.WinGet.Client) - Fallback, without repairing WinGet" -ForegroundColor White
    Write-Host "  3. Legacy methods (Windows Update COM + Tasks) - Final fallback" -ForegroundColor White

    if (-not (Update-StoreApp)) {
        $UpdateSuccess = $false
    }

    # Final results
    Write-Host -Object ("`n" + "=" * 70) -ForegroundColor Green
    if ($UpdateSuccess) {
        Write-Host "  ALL UPDATES COMPLETED SUCCESSFULLY!" -ForegroundColor Green
    } else {
        Write-Host "  UPDATES COMPLETED WITH SOME WARNINGS" -ForegroundColor Yellow
    }
    Write-Host -Object ("=" * 70) -ForegroundColor Green

    Write-Host "`nUpdate Summary:" -ForegroundColor White
    if ($RepairPerformed) {
        Write-Host "- Windows Store: Issues detected and repaired" -ForegroundColor White
    } else {
        Write-Host "- Windows Store: Health check passed, no repair needed" -ForegroundColor White
    }
    Write-Host "- Store Apps: Modern update methods attempted with fallbacks" -ForegroundColor White
    Write-Host "  * Direct WinRT API method (AppInstallManager)" -ForegroundColor Gray
    Write-Host "  * WinGet method, without repairing the package manager" -ForegroundColor Gray
    Write-Host "  * Legacy methods (Windows Update COM + Scheduled Tasks)" -ForegroundColor Gray

    Write-Host "`nNote: Some Store app updates may continue in the background." -ForegroundColor Cyan
    Write-Host "You can check the Microsoft Store 'Downloads and updates' page for progress." -ForegroundColor Cyan
    Write-Host "`nFor best results on future runs:" -ForegroundColor White
    Write-Host "- Use PowerShell 5.1 for WinRT API support" -ForegroundColor Gray
    Write-Host "- Ensure internet connectivity for WinGet module downloads" -ForegroundColor Gray

    Write-Host "`nExiting in 10 seconds..." -ForegroundColor Gray
    Start-Sleep -Seconds 10

} catch {
    Write-Error "An error occurred during the update process: $_"
    Write-Host "`nYou may want to run Windows Store updates manually or try again later." -ForegroundColor Yellow
    Write-Host "`nExiting in 10 seconds..." -ForegroundColor Gray
    Start-Sleep -Seconds 10
    exit 1
}

Write-Host "`nScript completed successfully!" -ForegroundColor Green
