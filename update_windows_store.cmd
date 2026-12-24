@echo off
rem Purpose: update Microsoft Store apps.

setlocal EnableExtensions DisableDelayedExpansion
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" || exit /b 1
set "WR_SELF=%~f0"
if defined WINDOWSRESCUE_EXTRACT goto :extract

:run
call :resolve_powershell
if errorlevel 1 exit /b 1
call :stage_payload
if errorlevel 1 exit /b 1
call :extract_payload
if errorlevel 1 goto :failed_write
"%PSEXE%" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -File "%WR_PS1%"
set "RC=%ERRORLEVEL%"
goto :cleanup

rem Honor WINDOWSRESCUE_EXTRACT without running the payload.
:extract
rem The extraction gate requires this caller-supplied path.
rem LINT:IGNORE E006
set "WR_PS1=%WINDOWSRESCUE_EXTRACT%"
set "WR_DIR="
call :resolve_powershell
if errorlevel 1 exit /b 1
call :extract_payload
exit /b %ERRORLEVEL%


rem Resolve 64-bit Windows PowerShell, including Sysnative on WoW64.
:resolve_powershell
set "PSEXE=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if defined PROCESSOR_ARCHITEW6432 set "PSEXE=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
if exist "%PSEXE%" exit /b 0
echo ERROR: Windows PowerShell was not found.
exit /b 1

rem Create a unique staging directory for the extracted payload.
:stage_payload
set "WR_DIR="
set "WR_STAGE_ROOT=%LOCALAPPDATA%\WindowsRescue"
"%SystemRoot%\System32\fltmc.exe" >nul 2>&1
if not errorlevel 1 set "WR_STAGE_ROOT=%SystemRoot%\Logs"
if /i "%WR_STAGE_ROOT%"=="%SystemRoot%\Logs" goto :stage_pick_dir
"%SystemRoot%\System32\net.exe" session >nul 2>&1
if not errorlevel 1 set "WR_STAGE_ROOT=%SystemRoot%\Logs"

:stage_pick_dir
if /i "%WR_STAGE_ROOT%"=="%SystemRoot%\Logs" goto :stage_elevated
if not exist "%WR_STAGE_ROOT%" md "%WR_STAGE_ROOT%"
if exist "%WR_STAGE_ROOT%" goto :stage_user
echo ERROR: Could not create a writable staging directory.
exit /b 1

:stage_user
set "WR_DIR=%WR_STAGE_ROOT%\stage_%RANDOM%_%RANDOM%"
goto :stage_make

:stage_elevated
set "WR_DIR=%WR_STAGE_ROOT%\WindowsRescue_stage_%RANDOM%_%RANDOM%"

:stage_make
md "%WR_DIR%"
if not errorlevel 1 goto :stage_ready
echo ERROR: Could not create a writable staging directory.
exit /b 1

:stage_ready
set "WR_PS1=%WR_DIR%\run.ps1"
exit /b 0


rem Extract the marked payload into WR_PS1 with CreateNew.
:extract_payload
set "WR_SELF=%~f0"
"%PSEXE%" -NoLogo -NoProfile -NonInteractive -Command "$ErrorActionPreference = 'Stop'; $self = $env:WR_SELF; if ([string]::IsNullOrWhiteSpace($self) -or -not [IO.File]::Exists($self)) { throw 'The launcher path is missing.' }; $bytes = [IO.File]::ReadAllBytes($self); for ($i = 0; $i -lt $bytes.Length; $i++) { if ($bytes[$i] -eq 10 -and ($i -eq 0 -or $bytes[$i - 1] -ne 13)) { throw 'The launcher must use CRLF line endings.' } }; $marker = [Text.Encoding]::ASCII.GetBytes([string]([char]13 + [char]10 + ':WR_PAYLOAD' + [char]13 + [char]10)); $offset = -1; for ($i = 0; $i -le ($bytes.Length - $marker.Length); $i++) { $ok = $true; for ($j = 0; $j -lt $marker.Length; $j++) { if ($bytes[$i + $j] -ne $marker[$j]) { $ok = $false; break } }; if ($ok) { $offset = $i } }; if ($offset -lt 0) { throw 'Invalid embedded payload' }; $dest = $env:WR_PS1; if (-not [string]::IsNullOrWhiteSpace($env:WINDOWSRESCUE_EXTRACT)) { $dest = $env:WINDOWSRESCUE_EXTRACT }; if ([string]::IsNullOrWhiteSpace($dest)) { throw 'The payload destination is missing.' }; if ([string]::IsNullOrWhiteSpace($env:WINDOWSRESCUE_EXTRACT) -and -not [string]::IsNullOrWhiteSpace($env:WR_DIR)) { $acl = New-Object System.Security.AccessControl.DirectorySecurity; $acl.SetAccessRuleProtection($true, $false); $inherit = [System.Security.AccessControl.InheritanceFlags]'ContainerInherit,ObjectInherit'; $none = [System.Security.AccessControl.PropagationFlags]::None; $allow = [System.Security.AccessControl.AccessControlType]::Allow; $rights = [System.Security.AccessControl.FileSystemRights]::FullControl; $identity = [Security.Principal.WindowsIdentity]::GetCurrent(); $principal = New-Object Security.Principal.WindowsPrincipal $identity; $ids = @($identity.User.Value); $owner = $identity.User.Value; if ($principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { $ids = @('S-1-5-18', 'S-1-5-32-544'); $owner = 'S-1-5-32-544' }; foreach ($sid in $ids) { $id = New-Object System.Security.Principal.SecurityIdentifier $sid; $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($id, $rights, $inherit, $none, $allow))) }; $acl.SetOwner((New-Object System.Security.Principal.SecurityIdentifier $owner)); Set-Acl -LiteralPath $env:WR_DIR -AclObject $acl }; $start = $offset + $marker.Length; $stream = [IO.File]::Open($dest, 'CreateNew', 'Write', 'None'); try { $stream.Write($bytes, $start, $bytes.Length - $start) } finally { $stream.Dispose() }; exit 0"
if errorlevel 1 exit /b 1
if not exist "%WR_PS1%" exit /b 1
exit /b 0

:failed_write
set "RC=1"
goto :cleanup

:cleanup
if defined WR_PS1 if exist "%WR_PS1%" del /f /q "%WR_PS1%"
if defined WR_DIR if exist "%WR_DIR%" rd "%WR_DIR%" || exit /b 1
exit /b %RC%

rem The remaining lines are PowerShell, not batch.
rem LINT:IGNORE S010
:WR_PAYLOAD
# Update Microsoft Store apps. WinRT is tried first. WinGet is a fallback
# and does not repair the package manager or change repository trust.
<#
.SYNOPSIS
    Windows Store Apps Update Script with Modern Methods
.DESCRIPTION
    Updates packages for the current user, using WinRT or Microsoft.WinGet.Client.
    Scheduling a background task is not evidence that the packages were updated.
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
            [void](Update-StoreAppLegacy)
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
        Write-Warning "Failed to update Store apps: $_"
        return $false
    }
}

function Import-WinGetClient {
    [CmdletBinding()]
    param()
    $winGetModule = Get-Module -ListAvailable -Name 'Microsoft.WinGet.Client' -ErrorAction SilentlyContinue
    if (-not $winGetModule) {
        Write-Host 'Installing Microsoft.WinGet.Client module...' -ForegroundColor Gray
        Install-Module -Name Microsoft.WinGet.Client -Repository PSGallery -Force -AllowClobber -Scope CurrentUser -ErrorAction Stop
    }
    else {
        Write-Host 'Microsoft.WinGet.Client module found, importing...' -ForegroundColor Gray
    }
    Import-Module -Name Microsoft.WinGet.Client -ErrorAction Stop
}

function Get-StorePackageIdFromFamily {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$PackageFamilyName)
    $publisherSuffix = '_8wekyb3d8bbwe'
    if ($PackageFamilyName.EndsWith($publisherSuffix, [StringComparison]::OrdinalIgnoreCase)) {
        return $PackageFamilyName.Substring(0, $PackageFamilyName.Length - $publisherSuffix.Length)
    }
    return $PackageFamilyName
}

function Test-WinGetPackageMatchesFamily {
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]$Package,
        [Parameter(Mandatory)][string]$PackageFamilyName,
        [Parameter(Mandatory)][string]$PackageId
    )
    $id = [string]$Package.Id
    if ([string]::IsNullOrWhiteSpace($id)) { return $false }
    if ($id -eq $PackageId -or $id -eq $PackageFamilyName) { return $true }
    if (-not $id.StartsWith('MSIX\', [StringComparison]::OrdinalIgnoreCase)) { return $false }
    $rest = $id.Substring(5)
    if ($rest.Equals($PackageFamilyName, [StringComparison]::OrdinalIgnoreCase)) { return $true }
    if ($rest.StartsWith($PackageFamilyName + '_', [StringComparison]::OrdinalIgnoreCase)) { return $true }
    if ($rest.StartsWith($PackageId + '_', [StringComparison]::OrdinalIgnoreCase)) { return $true }
    return $false
}

function Update-OneStorePackageViaWinGet {
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$PackageFamilyName)
    try {
        Import-WinGetClient
        $packageId = Get-StorePackageIdFromFamily -PackageFamilyName $PackageFamilyName
        Write-Host ("  Trying WinGet for {0} ({1})" -f $PackageFamilyName, $packageId) -ForegroundColor Gray
        $packages = @(Get-WinGetPackage -Source msstore -ErrorAction Stop | Where-Object {
                Test-WinGetPackageMatchesFamily -Package $_ -PackageFamilyName $PackageFamilyName -PackageId $packageId
            })
        if ($packages.Count -eq 0) {
            Write-Host ("  WinGet did not list {0}" -f $PackageFamilyName) -ForegroundColor Yellow
            return $false
        }
        foreach ($package in $packages) {
            if (-not $package.IsUpdateAvailable) {
                Write-Host ("  WinGet reports {0} is current" -f $package.Name) -ForegroundColor Green
                continue
            }
            Write-Host ("  Updating {0} with WinGet" -f $package.Name) -ForegroundColor Gray
            $result = Update-WinGetPackage -PSCatalogPackage $package -ErrorAction Stop
            if ($result.Status -match 'Cancel') {
                throw [OperationCanceledException]::new("Canceled: $($package.Name)")
            }
            if ($result.Status -ne 'Ok') {
                throw "Install status: $($result.Status); installer code: $($result.InstallerErrorCode)"
            }
            Write-Host ("  Updated {0} with WinGet" -f $package.Name) -ForegroundColor Green
        }
        return $true
    }
    catch [OperationCanceledException] { throw }
    catch {
        Write-Host ("  WinGet fallback failed for {0}: {1}" -f $PackageFamilyName, $_.Exception.Message) -ForegroundColor Yellow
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
        Import-WinGetClient

        # Update Store apps via WinGet
        Write-Host "Updating Microsoft Store apps via WinGet..." -ForegroundColor Gray

        # Get list of Store apps that can be updated
        $AvailableUpdates = @(Get-WinGetPackage -Source msstore -ErrorAction Stop | Where-Object IsUpdateAvailable)

        $UpdatedCount = 0
        $ErrorCount = 0

        if ($AvailableUpdates.Count -gt 0) {
            Write-Host "Found $($AvailableUpdates.Count) Store app updates available" -ForegroundColor White

            foreach ($Package in $AvailableUpdates) {
                try {
                    Write-Host "Updating: $($Package.Name)" -ForegroundColor Gray
                    $result = Update-WinGetPackage -PSCatalogPackage $Package -ErrorAction Stop
                    if ($result.Status -match 'Cancel') { throw [OperationCanceledException]::new("Canceled: $($Package.Name)") }
                    if ($result.Status -ne 'Ok') { throw "Install status: $($result.Status); installer code: $($result.InstallerErrorCode)" }
                    Write-Host "Updated: $($Package.Name)" -ForegroundColor Green
                    $UpdatedCount++
                }
                catch [OperationCanceledException] { throw }
                catch {
                    Write-Host "Failed to update $($Package.Name): $($_.Exception.Message)" -ForegroundColor Yellow
                    $ErrorCount++
                }
            }
            Write-Host "WinGet packages updated: $UpdatedCount; failed: $ErrorCount."
        } else {
            Write-Host "No Store app updates available via WinGet" -ForegroundColor Green
            return $true
        }

        if ($ErrorCount) { throw "WinGet failed for $ErrorCount package(s)." }
        return $true
    }
    catch {
        if ($AvailableUpdates.Count -gt 0) { throw }
        Write-Host "WinGet method failed: $($_.Exception.Message)" -ForegroundColor Yellow
        return $false
    }
}

function Wait-StoreInstall {
    param([Parameter(Mandatory)]$Item, [int]$MaxChecks = 101)
    for ($i = 0; $i -lt $MaxChecks; $i++) {
        $status = $Item.GetCurrentStatus()
        if ($null -eq $status) { throw 'Store update status unavailable.' }
        switch ([string]$status.InstallState) {
            'Completed' { return }
            'Canceled' { throw [OperationCanceledException]::new('Store update canceled.') }
            'Error' { throw "Store install error: $($status.ErrorCode)" }
        }
        if ($i % 10 -eq 0) { Write-Host "  $($status.InstallState): $($status.PercentComplete)%" }
        if ($i + 1 -lt $MaxChecks) { Start-Sleep -Seconds 3 }
    }
    throw 'Store update timed out; it may continue in the background.'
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
            if (-not $netTask.Wait(300000)) { throw 'Timed out awaiting Store request; it may still be running.' }
            $netTask.Result
        }

        # Initialize AppInstallManager
        Write-Host "Enabling Windows.ApplicationModel.Store.Preview.InstallControl.AppInstallManager WinRT type..." -ForegroundColor Gray
        [Windows.ApplicationModel.Store.Preview.InstallControl.AppInstallManager,Windows.ApplicationModel.Store.Preview,ContentType=WindowsRuntime] | Out-Null
        $appManager = New-Object -TypeName Windows.ApplicationModel.Store.Preview.InstallControl.AppInstallManager

        # Discover all installed Store apps dynamically
        Write-Host "Discovering installed Windows Store apps..." -ForegroundColor Gray
        $StoreApps = @(Get-AppxPackage -ErrorAction Stop | Where-Object {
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
        $ErrorCount = 0

        Write-Host "Found $($StoreApps.Count) Windows Store apps to check for updates" -ForegroundColor White
        Write-Host "Attempting to update all discovered Store apps..." -ForegroundColor White

        $requestAttempt = 0
        foreach ($app in $appsToUpdate) {
            $requestAttempt++
            $updateResult = $null
            try {
                Write-Host "`nRequesting update for: $app" -ForegroundColor Gray
                $updateOp = $appManager.UpdateAppByPackageFamilyNameAsync($app)
                $updateResult = Await $updateOp ([Windows.ApplicationModel.Store.Preview.InstallControl.AppInstallItem])

                if ($null -eq $updateResult) {
                    # Already-current apps return no install item; that is not a failure.
                    Write-Host "  No update needed or already up-to-date" -ForegroundColor Green
                    continue
                }

                Wait-StoreInstall -Item $updateResult
                $UpdatedCount++
            }
            catch [OperationCanceledException] { throw }
            catch {
                $cause = $_.Exception.GetBaseException()
                if ($cause -is [OperationCanceledException] -or $cause.HResult -eq -2147023673) { throw }
                # Access denied or not implemented on the very first request:
                # no install item was queued, so the fallback can run safely.
                if ($requestAttempt -eq 1 -and $null -eq $updateResult -and $cause.HResult -in @(-2147024891, -2147467263)) {
                    Write-Warning "WinRT update API unavailable: $($cause.Message)"
                    return $false
                }
                Write-Host "  Unexpected error: $($cause.Message)" -ForegroundColor Yellow
                # A missing Store file can still be updated by WinGet when no install item was queued.
                if ($null -eq $updateResult -and (Update-OneStorePackageViaWinGet -PackageFamilyName $app)) {
                    Write-Host "  WinGet recovered the failed WinRT request for $app" -ForegroundColor Green
                    continue
                }
                $ErrorCount++
            }
        }

        Write-Host "`nWinRT API update summary:" -ForegroundColor White
        Write-Host "  Total apps checked: $($appsToUpdate.Count)" -ForegroundColor White
        Write-Host "  Apps updated: $UpdatedCount" -ForegroundColor Green
        if ($ErrorCount -gt 0) {
            Write-Host "  Apps with errors: $ErrorCount" -ForegroundColor Yellow
        }
        if ($ErrorCount) { throw "WinRT failed for $ErrorCount package(s)." }
        return $true
    }
    catch {
        if ($appsToUpdate.Count -gt 0) { throw }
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
                $Task = Get-ScheduledTask -TaskPath ('\' + (Split-Path $TaskPath -Parent) + '\') -TaskName (Split-Path $TaskPath -Leaf) -ErrorAction SilentlyContinue
                if ($Task -and $Task.State -eq "Ready") {
                    try {
                        Start-ScheduledTask -InputObject $Task -ErrorAction Stop
                        Write-Host "Started task: $TaskPath" -ForegroundColor Gray
                        $TasksStarted++
                    }
                    catch { Write-Warning "Could not start ${TaskPath}: $_" }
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
        throw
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
        $store = Get-AppxPackage -Name Microsoft.WindowsStore -ErrorAction Stop
        $manifest = $null
        if ($store.InstallLocation) {
            $candidate = Join-Path $store.InstallLocation 'AppxManifest.xml'
            if (Test-Path -LiteralPath $candidate -PathType Leaf) { $manifest = $candidate }
        }
        if (-not $manifest) {
            # Locate an installed payload, but register it only for the invoking user.
            try { $candidates = Get-AppxPackage -AllUsers -Name Microsoft.WindowsStore -PackageTypeFilter Main -ErrorAction Stop }
            catch { throw "Cannot inspect staged Store packages: $_. Have an administrator verify or provision the Store package for this device, then rerun as the affected user." }
            foreach ($package in ($candidates | Where-Object { $_.InstallLocation -and $_.PackageFamilyName -eq 'Microsoft.WindowsStore_8wekyb3d8bbwe' } | Sort-Object { [version]$_.Version } -Descending)) {
                $candidate = Join-Path $package.InstallLocation 'AppxManifest.xml'
                if (Test-Path -LiteralPath $candidate -PathType Leaf) { $manifest = $candidate; break }
            }
        }
        if (-not $manifest) { throw 'No usable Store manifest. Have an administrator provision the Store package on this device, then rerun as the affected user.' }
        Add-AppxPackage -Register $manifest -DisableDevelopmentMode -ErrorAction Stop
        Write-Host "Windows Store re-registration completed." -ForegroundColor Green

        # Reset Windows Store data
        Write-Host "Resetting Windows Store data..." -ForegroundColor Gray
        $reset = Start-Process (Join-Path ([Environment]::SystemDirectory) 'wsreset.exe') -NoNewWindow -Wait -PassThru -ErrorAction Stop
        if ($reset.ExitCode -ne 0) { throw "wsreset exit code: $($reset.ExitCode)" }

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
    Write-Host "  3. Store background tasks - completion must be verified manually" -ForegroundColor White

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
    } elseif (-not $StoreIssuesFound) {
        Write-Host "- Windows Store: Health check passed, no repair needed" -ForegroundColor White
    } else {
        Write-Host "- Windows Store: Repair failed" -ForegroundColor Yellow
    }
    Write-Host "- Store Apps: Modern update methods attempted with fallbacks" -ForegroundColor White
    Write-Host "  * Direct WinRT API method (AppInstallManager)" -ForegroundColor Gray
    Write-Host "  * WinGet method, without repairing the package manager" -ForegroundColor Gray
    Write-Host "  * Store scheduled tasks" -ForegroundColor Gray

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

if (-not $UpdateSuccess) { exit 1 }
exit 0
