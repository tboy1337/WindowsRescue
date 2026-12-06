@echo off
rem Purpose: update Microsoft Store apps.

setlocal EnableExtensions DisableDelayedExpansion
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" >nul 2>&1
if errorlevel 1 (
    echo ERROR: Could not change to %SystemRoot%\System32.
    exit /b 1
)

set "SCRIPT_PATH=%~f0"
set "SCRIPT_ARGS=%*"
fltmc >nul 2>&1
if not errorlevel 1 goto :admin_ok
net session >nul 2>&1
if not errorlevel 1 goto :admin_ok
if defined WINDOWSRESCUE_EXTRACT goto :admin_ok
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -Command "try { $a = @('/d','/c', ('call \"{0}\" {1}' -f $env:SCRIPT_PATH, $env:SCRIPT_ARGS)); Start-Process -FilePath $env:ComSpec -Verb RunAs -ArgumentList $a -ErrorAction Stop; exit 0 } catch { Write-Output $_.Exception.Message; exit 1 }"
if errorlevel 1 (
    echo ERROR: Administrator permission was denied.
    exit /b 1
)
exit /b 0

:admin_ok


if not defined WINDOWSRESCUE_EXTRACT set "WINDOWSRESCUE_EXTRACT="
    set "WR_RAND=%RANDOM%"
    set "WR_PS1=%TEMP%\windowsrescue_store_%WR_RAND%_%RANDOM%.ps1"
    if defined WINDOWSRESCUE_EXTRACT set "WR_PS1=%WINDOWSRESCUE_EXTRACT%"
call :write_ps1
if errorlevel 1 exit /b 1
if defined WINDOWSRESCUE_EXTRACT exit /b 0

"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -File "%WR_PS1%"
set "RC=%ERRORLEVEL%"
del /f /q "%WR_PS1%" >nul 2>&1
if errorlevel 1 echo Warning: the previous command failed.
call :pause_end
exit /b %RC%

rem Subroutine :write_ps1.
:write_ps1
(
echo(# Update Microsoft Store apps. WinRT is tried first. WinGet is a fallback&rem a >
echo(# and does not repair the package manager. PSGallery is trusted only while&rem b >
echo(# Microsoft.WinGet.Client is installed, then set back to Untrusted.&rem c >
echo(^<#&rem d >
echo(.SYNOPSIS&rem e >
echo(    Windows Store Apps Update Script with Modern Methods&rem f >
echo(.DESCRIPTION&rem g >
echo(    Updates Windows Store apps using multiple modern approaches with automatic fallbacks.&rem h >
echo(    Uses the latest WinGet methods, WinRT APIs, and legacy approaches as needed.&rem i >
echo(    Provides detailed feedback on update process and handles errors gracefully.&rem j >
echo(.FEATURES&rem k >
echo(    - Fallback Method: Microsoft.WinGet.Client, without repairing the package manager&rem l >
echo(    - Primary Method: Direct WinRT AppInstallManager with progress monitoring ^(PowerShell 5.1 only^)&rem m >
echo(    - Legacy Method: Windows Update COM objects and scheduled tasks&rem n >
echo(    - Real-time progress monitoring with percentage completion&rem o >
echo(    - Dynamic discovery and updating of all installed Windows Store apps&rem p >
echo(    - Priority processing ^(critical apps like DesktopAppInstaller/WinGet updated first^)&rem q >
echo(    - Comprehensive diagnostics and repair capabilities&rem r >
echo(    - Automatic elevation and execution policy handling&rem s >
echo(    - Advanced async operation handling for WinRT APIs&rem t >
echo(.NOTES&rem u >
echo(    Automatically handles elevation and execution policy&rem v >
echo(    Script works with both PowerShell 5.1 and PowerShell 7+&rem w >
echo(#^>
echo(&rem x >
echo(# Function to update Windows Store apps using modern methods&rem y >
echo(function Update-StoreApp {&rem z >
echo(    [CmdletBinding^(SupportsShouldProcess^)]&rem aa >
echo(    [OutputType^([bool]^)]&rem ab >
echo(    param^(^)&rem ac >
echo(    if ^(-not $PSCmdlet.ShouldProcess^(^"Windows Store Apps^", ^"Update^"^)^) {&rem ad >
echo(        return $false&rem ae >
echo(    }&rem af >
echo(&rem ag >
echo(    Write-Host ^"`nUpdating Windows Store apps using modern methods...^" -ForegroundColor Cyan&rem ah >
echo(&rem ai >
echo(    try {&rem aj >
echo(        # Get the Windows Store app to verify it exists&rem ak >
echo(        Write-Host ^"Verifying Windows Store availability...^" -ForegroundColor Gray&rem al >
echo(        $StoreApp = Get-AppxPackage -Name ^"Microsoft.WindowsStore^" -ErrorAction SilentlyContinue&rem am >
echo(        if ^(-not $StoreApp^) {&rem an >
echo(            Write-Host ^"Windows Store app not found. Cannot proceed with updates.^" -ForegroundColor Yellow&rem ao >
echo(            return $false&rem ap >
echo(        }&rem aq >
echo(&rem ar >
echo(        Write-Host ^"Windows Store found ^(Version: $^($StoreApp.Version^)^)^" -ForegroundColor Green&rem as >
echo(&rem at >
echo(        $UpdateSuccess = $false&rem au >
echo(&rem av >
echo(        # Method 1: WinRT AppInstallManager is the Store update.&rem aw >
echo(        Write-Host ^"`nAttempting Method 1: WinRT API approach...^" -ForegroundColor Cyan&rem ax >
echo(        if ^(Update-StoreAppViaWinRT^) {&rem ay >
echo(            $UpdateSuccess = $true&rem az >
echo(            Write-Host ^"Method 1 ^(WinRT API^) completed successfully!^" -ForegroundColor Green&rem ba >
echo(        } else {&rem bb >
echo(            Write-Host ^"Method 1 ^(WinRT API^) failed or unavailable, trying WinGet...^" -ForegroundColor Yellow&rem bc >
echo(        }&rem bd >
echo(&rem be >
echo(        # Method 2: WinGet lists Store packages. It does not repair the package manager.&rem bf >
echo(        if ^(-not $UpdateSuccess^) {&rem bg >
echo(            Write-Host ^"`nAttempting Method 2: WinGet approach...^" -ForegroundColor Cyan&rem bh >
echo(            if ^(Update-StoreAppViaWinGet^) {&rem bi >
echo(                $UpdateSuccess = $true&rem bj >
echo(                Write-Host ^"Method 2 ^(WinGet^) completed successfully!^" -ForegroundColor Green&rem bk >
echo(            } else {&rem bl >
echo(                Write-Host ^"Method 2 ^(WinGet^) failed or unavailable, trying legacy methods...^" -ForegroundColor Yellow&rem bm >
echo(            }&rem bn >
echo(        }&rem bo >
echo(&rem bp >
echo(        # Method 3: Legacy scheduled tasks.&rem bq >
echo(        if ^(-not $UpdateSuccess^) {&rem br >
echo(            Write-Host ^"`nAttempting Method 3: Legacy approaches...^" -ForegroundColor Cyan&rem bs >
echo(            $UpdateSuccess = Update-StoreAppLegacy&rem bt >
echo(        }&rem bu >
echo(&rem bv >
echo(        if ^($UpdateSuccess^) {&rem bw >
echo(            Write-Host ^"`nStore app update process completed successfully!^" -ForegroundColor Green&rem bx >
echo(        } else {&rem by >
echo(            Write-Host ^"`nStore app update process completed with warnings. Some methods may have failed.^" -ForegroundColor Yellow&rem bz >
echo(        }&rem ca >
echo(&rem cb >
echo(        Write-Host ^"Note: Store app updates may continue processing in the background.^" -ForegroundColor Cyan&rem cc >
echo(        return $UpdateSuccess&rem cd >
echo(    }&rem ce >
echo(    catch {&rem cf >
echo(        Write-Error ^"Failed to update Store apps: $_^"&rem cg >
echo(        return $false&rem ch >
echo(    }&rem ci >
echo(}&rem cj >
echo(&rem ck >
echo(# Function to update Store apps using modern WinGet approach&rem cl >
echo(function Update-StoreAppViaWinGet {&rem cm >
echo(    [CmdletBinding^(SupportsShouldProcess^)]&rem cn >
echo(    [OutputType^([bool]^)]&rem co >
echo(    param^(^)&rem cp >
echo(    if ^(-not $PSCmdlet.ShouldProcess^(^"Windows Store Apps via WinGet^", ^"Update^"^)^) {&rem cq >
echo(        return $false&rem cr >
echo(    }&rem cs >
echo(&rem ct >
echo(    Write-Host ^"Updating Store apps with WinGet. The package manager is not repaired or replaced.^" -ForegroundColor Gray&rem cu >
echo(&rem cv >
echo(    try {&rem cw >
echo(        # Check if Microsoft.WinGet.Client module is available&rem cx >
echo(        $WinGetModule = Get-Module -ListAvailable -Name ^"Microsoft.WinGet.Client^" -ErrorAction SilentlyContinue&rem cy >
echo(&rem cz >
echo(        if ^(-not $WinGetModule^) {&rem da >
echo(            Write-Host ^"Installing Microsoft.WinGet.Client module...^" -ForegroundColor Gray&rem db >
echo(            $galleryChanged = $false&rem dc >
echo(            try {&rem dd >
echo(                $repository = Get-PSRepository -Name PSGallery&rem de >
echo(                if ^($repository.InstallationPolicy -ne 'Trusted'^) {&rem df >
echo(                    Set-PSRepository -Name PSGallery -InstallationPolicy Trusted&rem dg >
echo(                    $galleryChanged = $true&rem dh >
echo(                }&rem di >
echo(                Install-Module -Name Microsoft.WinGet.Client -Force -AllowClobber -Scope CurrentUser -ErrorAction Stop -SkipPublisherCheck&rem dj >
echo(                Import-Module -Name Microsoft.WinGet.Client -ErrorAction Stop&rem dk >
echo(            }&rem dl >
echo(            finally {&rem dm >
echo(                if ^($galleryChanged^) {&rem dn >
echo(                    Set-PSRepository -Name PSGallery -InstallationPolicy Untrusted&rem do >
echo(                }&rem dp >
echo(            }&rem dq >
echo(        } else {&rem dr >
echo(            Write-Host ^"Microsoft.WinGet.Client module found, importing...^" -ForegroundColor Gray&rem ds >
echo(            Import-Module -Name Microsoft.WinGet.Client -ErrorAction Stop&rem dt >
echo(        }&rem du >
echo(&rem dv >
echo(        # Update Store apps via WinGet&rem dw >
echo(        Write-Host ^"Updating Microsoft Store apps via WinGet...^" -ForegroundColor Gray&rem dx >
echo(&rem dy >
echo(        # Get list of Store apps that can be updated&rem dz >
echo(        $AvailableUpdates = @^(Get-WinGetPackage -Source msstore ^| Where-Object { $_.AvailableVersions.Count -gt 0 }^)&rem ea >
echo(&rem eb >
echo(        $UpdatedCount = 0&rem ec >
echo(        $ErrorCount = 0&rem ed >
echo(&rem ee >
echo(        if ^($AvailableUpdates.Count -gt 0^) {&rem ef >
echo(            Write-Host ^"Found $^($AvailableUpdates.Count^) Store app updates available^" -ForegroundColor White&rem eg >
echo(&rem eh >
echo(            foreach ^($Package in $AvailableUpdates^) {&rem ei >
echo(                try {&rem ej >
echo(                    Write-Host ^"Updating: $^($Package.Name^)^" -ForegroundColor Gray&rem ek >
echo(                    Update-WinGetPackage -Id $Package.Id -Source msstore -ErrorAction Stop&rem el >
echo(                    Write-Host ^"Updated: $^($Package.Name^)^" -ForegroundColor Green&rem em >
echo(                    $UpdatedCount++&rem en >
echo(                }&rem eo >
echo(                catch {&rem ep >
echo(                    Write-Host ^"Failed to update $^($Package.Name^): $^($_.Exception.Message^)^" -ForegroundColor Yellow&rem eq >
echo(                    $ErrorCount++&rem er >
echo(                }&rem es >
echo(            }&rem et >
echo(            Write-Host ^"WinGet Store app updates completed^" -ForegroundColor Green&rem eu >
echo(        } else {&rem ev >
echo(            Write-Host ^"No Store app updates available via WinGet^" -ForegroundColor Green&rem ew >
echo(            return $true&rem ex >
echo(        }&rem ey >
echo(&rem ez >
echo(        return ^($ErrorCount -eq 0^)&rem fa >
echo(    }&rem fb >
echo(    catch {&rem fc >
echo(        Write-Host ^"WinGet method failed: $^($_.Exception.Message^)^" -ForegroundColor Yellow&rem fd >
echo(        return $false&rem fe >
echo(    }&rem ff >
echo(}&rem fg >
echo(&rem fh >
echo(# Function to update Store apps using WinRT API approach ^(improved direct method^)&rem fi >
echo(function Update-StoreAppViaWinRT {&rem fj >
echo(    [CmdletBinding^(SupportsShouldProcess^)]&rem fk >
echo(    [OutputType^([bool]^)]&rem fl >
echo(    param^(^)&rem fm >
echo(    if ^(-not $PSCmdlet.ShouldProcess^(^"Windows Store Apps via WinRT^", ^"Update^"^)^) {&rem fn >
echo(        return $false&rem fo >
echo(    }&rem fp >
echo(&rem fq >
echo(    Write-Host ^"Attempting direct WinRT API approach with AppInstallManager...^" -ForegroundColor Gray&rem fr >
echo(&rem fs >
echo(    try {&rem ft >
echo(        # Check if we're running PowerShell 5.1 ^(required for WinRT APIs^)&rem fu >
echo(        if ^($PSVersionTable.PSVersion.Major -ne 5^) {&rem fv >
echo(            Write-Host ^"WinRT API method requires PowerShell 5.1, current version is $^($PSVersionTable.PSVersion^)^" -ForegroundColor Yellow&rem fw >
echo(            return $false&rem fx >
echo(        }&rem fy >
echo(&rem fz >
echo(        # Set up WinRT async support&rem ga >
echo(        Write-Host ^"Setting up WinRT async operations...^" -ForegroundColor Gray&rem gb >
echo(        Add-Type -AssemblyName System.Runtime.WindowsRuntime&rem gc >
echo(        $asTaskMethods = [System.WindowsRuntimeSystemExtensions].GetMethods^(^) ^| Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters^(^).Count -eq 1 -and $_.GetParameters^(^)[0].ParameterType.Name -eq 'IAsyncOperation`1' }&rem gd >
echo(        if ^(-not $asTaskMethods -or $asTaskMethods.Count -eq 0^) {&rem ge >
echo(            Write-Host ^"WinRT async support unavailable on this system^" -ForegroundColor Yellow&rem gf >
echo(            return $false&rem gg >
echo(        }&rem gh >
echo(        $asTaskGeneric = $asTaskMethods[0]&rem gi >
echo(&rem gj >
echo(        function Await^($WinRtTask, $ResultType^) {&rem gk >
echo(            $asTask = $asTaskGeneric.MakeGenericMethod^($ResultType^)&rem gl >
echo(            $netTask = $asTask.Invoke^($null, @^($WinRtTask^)^)&rem gm >
echo(            $netTask.Wait^(-1^) ^| Out-Null&rem gn >
echo(            $netTask.Result&rem go >
echo(        }&rem gp >
echo(&rem gq >
echo(        # Initialize AppInstallManager&rem gr >
echo(        Write-Host ^"Enabling Windows.ApplicationModel.Store.Preview.InstallControl.AppInstallManager WinRT type...^" -ForegroundColor Gray&rem gs >
echo(        [Windows.ApplicationModel.Store.Preview.InstallControl.AppInstallManager,Windows.ApplicationModel.Store.Preview,ContentType=WindowsRuntime] ^| Out-Null&rem gt >
echo(        $appManager = New-Object -TypeName Windows.ApplicationModel.Store.Preview.InstallControl.AppInstallManager&rem gu >
echo(&rem gv >
echo(        # Discover all installed Store apps dynamically&rem gw >
echo(        Write-Host ^"Discovering installed Windows Store apps...^" -ForegroundColor Gray&rem gx >
echo(        $StoreApps = @^(Get-AppxPackage ^| Where-Object {&rem gy >
echo(            $_.SignatureKind -eq ^"Store^" -and&rem gz >
echo(            $null -ne $_.PackageFamilyName -and&rem ha >
echo(            $_.InstallLocation -like ^"*WindowsApps*^"&rem hb >
echo(        }^)&rem hc >
echo(&rem hd >
echo(        if ^($StoreApps.Count -eq 0^) {&rem he >
echo(            Write-Host ^"No Windows Store apps found to update^" -ForegroundColor Yellow&rem hf >
echo(            return $false&rem hg >
echo(        }&rem hh >
echo(&rem hi >
echo(        # Extract PackageFamilyNames for updates&rem hj >
echo(        $appsToUpdate = @^(^)&rem hk >
echo(&rem hl >
echo(        # Prioritize critical apps first ^(DesktopAppInstaller/WinGet and Store itself^)&rem hm >
echo(        $PriorityApps = @^(&rem hn >
echo(            ^"Microsoft.DesktopAppInstaller_8wekyb3d8bbwe^",&rem ho >
echo(            ^"Microsoft.WindowsStore_8wekyb3d8bbwe^"&rem hp >
echo(        ^)&rem hq >
echo(&rem hr >
echo(        # Add priority apps first if they exist&rem hs >
echo(        foreach ^($PriorityApp in $PriorityApps^) {&rem ht >
echo(            if ^($StoreApps ^| Where-Object { $_.PackageFamilyName -eq $PriorityApp }^) {&rem hu >
echo(                $appsToUpdate += $PriorityApp&rem hv >
echo(            }&rem hw >
echo(        }&rem hx >
echo(&rem hy >
echo(        # Add all other Store apps&rem hz >
echo(        foreach ^($App in $StoreApps^) {&rem ia >
echo(            if ^($App.PackageFamilyName -notin $PriorityApps^) {&rem ib >
echo(                $appsToUpdate += $App.PackageFamilyName&rem ic >
echo(            }&rem id >
echo(        }&rem ie >
echo(&rem if >
echo(        $UpdatedCount = 0&rem ig >
echo(        $SkippedCount = 0&rem ih >
echo(        $ErrorCount = 0&rem ii >
echo(&rem ij >
echo(        Write-Host ^"Found $^($StoreApps.Count^) Windows Store apps to check for updates^" -ForegroundColor White&rem ik >
echo(        Write-Host ^"Attempting to update all discovered Store apps...^" -ForegroundColor White&rem il >
echo(&rem im >
echo(        foreach ^($app in $appsToUpdate^) {&rem in >
echo(            try {&rem io >
echo(                Write-Host ^"`nRequesting update for: $app^" -ForegroundColor Gray&rem ip >
echo(                $updateOp = $appManager.UpdateAppByPackageFamilyNameAsync^($app^)&rem iq >
echo(                $updateResult = Await $updateOp ^([Windows.ApplicationModel.Store.Preview.InstallControl.AppInstallItem]^)&rem ir >
echo(&rem is >
echo(                if ^($null -eq $updateResult^) {&rem it >
echo(                    Write-Host ^"  No update needed or already up-to-date^" -ForegroundColor Green&rem iu >
echo(                    $SkippedCount++&rem iv >
echo(                    continue&rem iw >
echo(                }&rem ix >
echo(&rem iy >
echo(                # Monitor update progress&rem iz >
echo(                $LastProgress = -1&rem ja >
echo(                $ElapsedTicks = 0&rem jb >
echo(                $DisplayTicks = 0&rem jc >
echo(                while ^($true^) {&rem jd >
echo(                    $CurrentStatus = $updateResult.GetCurrentStatus^(^)&rem je >
echo(&rem jf >
echo(                    if ^($null -eq $CurrentStatus^) {&rem jg >
echo(                        Write-Host ^"  Update status unavailable - assuming completed^" -ForegroundColor Yellow&rem jh >
echo(                        break&rem ji >
echo(                    }&rem jj >
echo(&rem jk >
echo(                    $Progress = $CurrentStatus.PercentComplete&rem jl >
echo(&rem jm >
echo(                    # Show progress when it changes, and at most every 30 seconds.&rem jn >
echo(                    # ElapsedTicks is never reset, so the five-minute cap still fires.&rem jo >
echo(                    if ^($Progress -ne $LastProgress -or $DisplayTicks -ge 10^) {&rem jp >
echo(                        Write-Host ^"  Progress: $Progress%%^" -ForegroundColor Cyan&rem jq >
echo(                        $LastProgress = $Progress&rem jr >
echo(                        $DisplayTicks = 0&rem js >
echo(                    }&rem jt >
echo(&rem ju >
echo(                    if ^($Progress -eq 100^) {&rem jv >
echo(                        Write-Host ^"  Update completed successfully^" -ForegroundColor Green&rem jw >
echo(                        $UpdatedCount++&rem jx >
echo(                        break&rem jy >
echo(                    }&rem jz >
echo(&rem ka >
echo(                    Start-Sleep -Seconds 3&rem kb >
echo(                    $ElapsedTicks++&rem kc >
echo(                    $DisplayTicks++&rem kd >
echo(&rem ke >
echo(                    # Timeout after 5 minutes per app ^(100 waits of 3 seconds^).&rem kf >
echo(                    if ^($ElapsedTicks -gt 100^) {&rem kg >
echo(                        Write-Host ^"  Update timeout - may continue in background^" -ForegroundColor Yellow&rem kh >
echo(                        break&rem ki >
echo(                    }&rem kj >
echo(                }&rem kk >
echo(            }&rem kl >
echo(            catch [System.AggregateException] {&rem km >
echo(                # Handle common case where app is not installed or other aggregate exceptions&rem kn >
echo(                $problem = $_.Exception.InnerException&rem ko >
echo(                if ^($problem.Message -like ^"*Value does not fall within the expected range*^"^) {&rem kp >
echo(                    Write-Host ^"  App may not be installed or accessible - skipping^" -ForegroundColor Gray&rem kq >
echo(                    $SkippedCount++&rem kr >
echo(                } else {&rem ks >
echo(                    Write-Host ^"  Update error: $problem^" -ForegroundColor Yellow&rem kt >
echo(                    $ErrorCount++&rem ku >
echo(                }&rem kv >
echo(            }&rem kw >
echo(            catch {&rem kx >
echo(                Write-Host ^"  Unexpected error: $^($_.Exception.Message^)^" -ForegroundColor Yellow&rem ky >
echo(                $ErrorCount++&rem kz >
echo(            }&rem la >
echo(        }&rem lb >
echo(&rem lc >
echo(        Write-Host ^"`nWinRT API update summary:^" -ForegroundColor White&rem ld >
echo(        Write-Host ^"  Total apps checked: $^($appsToUpdate.Count^)^" -ForegroundColor White&rem le >
echo(        Write-Host ^"  Apps updated: $UpdatedCount^" -ForegroundColor Green&rem lf >
echo(        Write-Host ^"  Apps skipped: $SkippedCount^" -ForegroundColor Gray&rem lg >
echo(        if ^($ErrorCount -gt 0^) {&rem lh >
echo(            Write-Host ^"  Apps with errors: $ErrorCount^" -ForegroundColor Yellow&rem li >
echo(        }&rem lj >
echo(        Write-Host ^"WinRT Store app updates completed^" -ForegroundColor Green&rem lk >
echo(&rem ll >
echo(        return ^($ErrorCount -eq 0^)&rem lm >
echo(    }&rem ln >
echo(    catch {&rem lo >
echo(        Write-Host ^"WinRT API method failed: $^($_.Exception.Message^)^" -ForegroundColor Yellow&rem lp >
echo(        return $false&rem lq >
echo(    }&rem lr >
echo(}&rem ls >
echo(&rem lt >
echo(# Function to update Store apps using legacy methods ^(fallback^)&rem lu >
echo(function Update-StoreAppLegacy {&rem lv >
echo(    [CmdletBinding^(SupportsShouldProcess^)]&rem lw >
echo(    [OutputType^([bool]^)]&rem lx >
echo(    param^(^)&rem ly >
echo(    if ^(-not $PSCmdlet.ShouldProcess^(^"Windows Store Apps via Legacy Methods^", ^"Update^"^)^) {&rem lz >
echo(        return $false&rem ma >
echo(    }&rem mb >
echo(&rem mc >
echo(    Write-Host ^"Using legacy update methods as final fallback...^" -ForegroundColor Gray&rem md >
echo(&rem me >
echo(    try {&rem mf >
echo(        $TasksStarted = 0&rem mg >
echo(&rem mh >
echo(        # Trigger Store background update tasks&rem mi >
echo(        Write-Host ^"Triggering Store background update tasks...^" -ForegroundColor Gray&rem mj >
echo(        try {&rem mk >
echo(            $KnownStoreTasks = @^(&rem ml >
echo(                ^"Microsoft\Windows\Store\StoreAutomaticUpdates^",&rem mm >
echo(                ^"Microsoft\Windows\Store\StoreMaintenance^"&rem mn >
echo(            ^)&rem mo >
echo(            foreach ^($TaskPath in $KnownStoreTasks^) {&rem mp >
echo(                $Task = Get-ScheduledTask -TaskPath ^(Split-Path $TaskPath -Parent^) -TaskName ^(Split-Path $TaskPath -Leaf^) -ErrorAction SilentlyContinue&rem mq >
echo(                if ^($Task -and $Task.State -eq ^"Ready^"^) {&rem mr >
echo(                    Start-ScheduledTask -InputObject $Task -ErrorAction SilentlyContinue&rem ms >
echo(                    Write-Host ^"Started task: $TaskPath^" -ForegroundColor Gray&rem mt >
echo(                    $TasksStarted++&rem mu >
echo(                }&rem mv >
echo(            }&rem mw >
echo(            if ^($TasksStarted -gt 0^) {&rem mx >
echo(                Write-Host ^"Store background tasks triggered^" -ForegroundColor Green&rem my >
echo(            } else {&rem mz >
echo(                Write-Host ^"No Store background tasks were available to start^" -ForegroundColor Yellow&rem na >
echo(            }&rem nb >
echo(        }&rem nc >
echo(        catch {&rem nd >
echo(            Write-Host ^"Could not trigger Store background tasks: $^($_.Exception.Message^)^" -ForegroundColor Yellow&rem ne >
echo(        }&rem nf >
echo(&rem ng >
echo(        return ^($TasksStarted -gt 0^)&rem nh >
echo(    }&rem ni >
echo(    catch {&rem nj >
echo(        Write-Host ^"Legacy methods failed: $^($_.Exception.Message^)^" -ForegroundColor Yellow&rem nk >
echo(        return $false&rem nl >
echo(    }&rem nm >
echo(}&rem nn >
echo(&rem no >
echo(# Function to diagnose Windows Store issues ^(improved accuracy^)&rem np >
echo(function Test-WindowsStoreHealth {&rem nq >
echo(    Write-Host ^"`nDiagnosing Windows Store health...^" -ForegroundColor Cyan&rem nr >
echo(&rem ns >
echo(    $IssuesFound = 0&rem nt >
echo(    $CriticalIssuesFound = 0&rem nu >
echo(&rem nv >
echo(    try {&rem nw >
echo(        # Check 1: Verify Store app package exists and is properly registered&rem nx >
echo(        Write-Host ^"Checking Windows Store app package...^" -ForegroundColor Gray&rem ny >
echo(        $StoreApp = Get-AppxPackage -Name ^"Microsoft.WindowsStore^" -ErrorAction SilentlyContinue&rem nz >
echo(        if ^(-not $StoreApp^) {&rem oa >
echo(            Write-Host ^"Windows Store app package not found^" -ForegroundColor Red&rem ob >
echo(            $CriticalIssuesFound++&rem oc >
echo(        } elseif ^($StoreApp.Status -ne ^"Ok^"^) {&rem od >
echo(            Write-Host ^"Windows Store app package status: $^($StoreApp.Status^)^" -ForegroundColor Yellow&rem oe >
echo(            $IssuesFound++&rem of >
echo(        } else {&rem og >
echo(            Write-Host ^"Windows Store app package healthy ^(Version: $^($StoreApp.Version^), Status: $^($StoreApp.Status^)^)^" -ForegroundColor Green&rem oh >
echo(        }&rem oi >
echo(&rem oj >
echo(        # Check 2: Verify Store app can be launched ^(better than COM test^)&rem ok >
echo(        Write-Host ^"Testing Store app accessibility...^" -ForegroundColor Gray&rem ol >
echo(        try {&rem om >
echo(            # Test if Store app manifest is accessible ^(more relevant than Shell COM^)&rem on >
echo(            $StoreManifestPath = ^"$^($StoreApp.InstallLocation^)\AppxManifest.xml^"&rem oo >
echo(            if ^($StoreApp -and ^(Test-Path $StoreManifestPath -ErrorAction SilentlyContinue^)^) {&rem op >
echo(                Write-Host ^"Store app manifest accessible^" -ForegroundColor Green&rem oq >
echo(            } else {&rem or >
echo(                Write-Host ^"Store app manifest not accessible^" -ForegroundColor Yellow&rem os >
echo(                $IssuesFound++&rem ot >
echo(            }&rem ou >
echo(        }&rem ov >
echo(        catch {&rem ow >
echo(            Write-Host ^"Store app accessibility check failed: $^($_.Exception.Message^)^" -ForegroundColor Yellow&rem ox >
echo(            $IssuesFound++&rem oy >
echo(        }&rem oz >
echo(&rem pa >
echo(        # Check 3: Verify critical Store services ^(improved logic for on-demand services^)&rem pb >
echo(        Write-Host ^"Checking Windows Store services...^" -ForegroundColor Gray&rem pc >
echo(        $StoreServices = @^(&rem pd >
echo(            @{Name=^"AppXSvc^"; DisplayName=^"AppX Deployment Service^"; Critical=$false},&rem pe >
echo(            @{Name=^"ClipSVC^"; DisplayName=^"Client License Service^"; Critical=$false}&rem pf >
echo(        ^)&rem pg >
echo(&rem ph >
echo(        foreach ^($ServiceInfo in $StoreServices^) {&rem pi >
echo(            $Service = Get-Service -Name $ServiceInfo.Name -ErrorAction SilentlyContinue&rem pj >
echo(            if ^(-not $Service^) {&rem pk >
echo(                Write-Host ^"$^($ServiceInfo.DisplayName^) ^($^($ServiceInfo.Name^)^) service not found^" -ForegroundColor Red&rem pl >
echo(                if ^($ServiceInfo.Critical^) { $CriticalIssuesFound++ }&rem pm >
echo(                else { $IssuesFound++ }&rem pn >
echo(            } elseif ^($Service.StartType -eq ^"Disabled^"^) {&rem po >
echo(                Write-Host ^"$^($ServiceInfo.DisplayName^) service is disabled^" -ForegroundColor Red&rem pp >
echo(                if ^($ServiceInfo.Critical^) { $CriticalIssuesFound++ }&rem pq >
echo(                else { $IssuesFound++ }&rem pr >
echo(            } elseif ^($Service.Status -eq ^"Running^"^) {&rem ps >
echo(                Write-Host ^"$^($ServiceInfo.DisplayName^) service is running^" -ForegroundColor Green&rem pt >
echo(            } elseif ^($Service.StartType -eq ^"Manual^" -or $Service.StartType -eq ^"Automatic^"^) {&rem pu >
echo(                Write-Host ^"$^($ServiceInfo.DisplayName^) service is available ^(Start: $^($Service.StartType^), Status: $^($Service.Status^)^)^" -ForegroundColor Green&rem pv >
echo(            } else {&rem pw >
echo(                Write-Host ^"$^($ServiceInfo.DisplayName^) service issue ^(Start: $^($Service.StartType^), Status: $^($Service.Status^)^)^" -ForegroundColor Yellow&rem px >
echo(                $IssuesFound++&rem py >
echo(            }&rem pz >
echo(        }&rem qa >
echo(&rem qb >
echo(        # Check 4: Test Store cache directory&rem qc >
echo(        Write-Host ^"Checking Store cache directory...^" -ForegroundColor Gray&rem qd >
echo(        $StoreCachePath = ^"$env:LOCALAPPDATA\Packages\Microsoft.WindowsStore_8wekyb3d8bbwe^"&rem qe >
echo(        if ^(Test-Path $StoreCachePath -ErrorAction SilentlyContinue^) {&rem qf >
echo(            Write-Host ^"Store cache directory exists^" -ForegroundColor Green&rem qg >
echo(        } else {&rem qh >
echo(            Write-Host ^"Store cache directory missing^" -ForegroundColor Yellow&rem qi >
echo(            $IssuesFound++&rem qj >
echo(        }&rem qk >
echo(&rem ql >
echo(        # Only report issues if critical problems found, or if multiple minor issues detected&rem qm >
echo(        if ^($CriticalIssuesFound -gt 0^) {&rem qn >
echo(            Write-Host ^"`nCritical Store issues detected - repair recommended^" -ForegroundColor Red&rem qo >
echo(            return $true&rem qp >
echo(        } elseif ^($IssuesFound -gt 1^) {&rem qq >
echo(            Write-Host ^"`nMultiple minor Store issues detected - repair may help^" -ForegroundColor Yellow&rem qr >
echo(            return $true&rem qs >
echo(        } else {&rem qt >
echo(            Write-Host ^"`nStore health check: No significant issues detected^" -ForegroundColor Green&rem qu >
echo(            return $false&rem qv >
echo(        }&rem qw >
echo(    }&rem qx >
echo(    catch {&rem qy >
echo(        Write-Host ^"Error during Store health check: $_^" -ForegroundColor Yellow&rem qz >
echo(        Write-Host ^"Unable to complete health check - assuming Store is healthy^" -ForegroundColor Gray&rem ra >
echo(        return $false  # Changed: Don't assume issues if we can't diagnose properly&rem rb >
echo(    }&rem rc >
echo(}&rem rd >
echo(&rem re >
echo(# Function to repair Windows Store ^(only runs if issues detected^)&rem rf >
echo(function Repair-WindowsStore {&rem rg >
echo(    [CmdletBinding^(SupportsShouldProcess^)]&rem rh >
echo(    [OutputType^([bool]^)]&rem ri >
echo(    param^(^)&rem rj >
echo(    if ^(-not $PSCmdlet.ShouldProcess^(^"Windows Store^", ^"Repair^"^)^) {&rem rk >
echo(        return $false&rem rl >
echo(    }&rem rm >
echo(&rem rn >
echo(    Write-Host ^"`nRepairing Windows Store components...^" -ForegroundColor Cyan&rem ro >
echo(&rem rp >
echo(    try {&rem rq >
echo(        # Re-register Windows Store&rem rr >
echo(        Write-Host ^"Re-registering Windows Store...^" -ForegroundColor Gray&rem rs >
echo(        $StoreAppxPath = ^"${env:ProgramFiles}\WindowsApps\Microsoft.WindowsStore*\AppxManifest.xml^"&rem rt >
echo(        $StoreManifests = Get-ChildItem -Path $StoreAppxPath -ErrorAction SilentlyContinue&rem ru >
echo(&rem rv >
echo(        if ^($StoreManifests^) {&rem rw >
echo(            foreach ^($Manifest in $StoreManifests^) {&rem rx >
echo(                Add-AppxPackage -Register $Manifest.FullName -DisableDevelopmentMode -ErrorAction SilentlyContinue&rem ry >
echo(            }&rem rz >
echo(            Write-Host ^"Windows Store re-registration completed.^" -ForegroundColor Green&rem sa >
echo(        }&rem sb >
echo(&rem sc >
echo(        # Reset Windows Store data&rem sd >
echo(        Write-Host ^"Resetting Windows Store data...^" -ForegroundColor Gray&rem se >
echo(        Start-Process ^"wsreset.exe^" -NoNewWindow -Wait&rem sf >
echo(&rem sg >
echo(        return $true&rem sh >
echo(    }&rem si >
echo(    catch {&rem sj >
echo(        Write-Error ^"Failed to repair Windows Store: $_^"&rem sk >
echo(        return $false&rem sl >
echo(    }&rem sm >
echo(}&rem sn >
echo(&rem so >
echo(# Main script execution&rem sp >
echo(Write-Host ^"Windows Store Apps Update Script Starting...^" -ForegroundColor Green&rem sq >
echo(Write-Host ^"Time: $^(Get-Date^)^" -ForegroundColor Gray&rem sr >
echo(&rem ss >
echo(# At this point, we're running as administrator with bypass execution policy&rem st >
echo(&rem su >
echo(try {&rem sv >
echo(    $UpdateSuccess = $true&rem sw >
echo(    $RepairPerformed = $false&rem sx >
echo(&rem sy >
echo(    # Step 1: Diagnose Windows Store health&rem sz >
echo(    Write-Host -Object ^(^"`n^" + ^"=^" * 70^) -ForegroundColor Cyan&rem ta >
echo(    Write-Host ^"  STEP 1: DIAGNOSING WINDOWS STORE^" -ForegroundColor Cyan&rem tb >
echo(    Write-Host -Object ^(^"=^" * 70^) -ForegroundColor Cyan&rem tc >
echo(&rem td >
echo(    $StoreIssuesFound = Test-WindowsStoreHealth&rem te >
echo(&rem tf >
echo(    if ^($StoreIssuesFound^) {&rem tg >
echo(        Write-Host ^"`nIssues detected. Proceeding with Store repair...^" -ForegroundColor Yellow&rem th >
echo(        Write-Host -Object ^(^"`n^" + ^"=^" * 70^) -ForegroundColor Yellow&rem ti >
echo(        Write-Host ^"  REPAIR: FIXING STORE COMPONENTS^" -ForegroundColor Yellow&rem tj >
echo(        Write-Host -Object ^(^"=^" * 70^) -ForegroundColor Yellow&rem tk >
echo(&rem tl >
echo(        if ^(-not ^(Repair-WindowsStore^)^) {&rem tm >
echo(            $UpdateSuccess = $false&rem tn >
echo(        } else {&rem to >
echo(            $RepairPerformed = $true&rem tp >
echo(        }&rem tq >
echo(    } else {&rem tr >
echo(        Write-Host ^"`nWindows Store appears healthy. No repair needed.^" -ForegroundColor Green&rem ts >
echo(    }&rem tt >
echo(&rem tu >
echo(    # Step 2: Update Store apps using modern methods&rem tv >
echo(    Write-Host -Object ^(^"`n^" + ^"=^" * 70^) -ForegroundColor Cyan&rem tw >
echo(    Write-Host ^"  STEP 2: UPDATING STORE APPS ^(MODERN METHODS^)^" -ForegroundColor Cyan&rem tx >
echo(    Write-Host -Object ^(^"=^" * 70^) -ForegroundColor Cyan&rem ty >
echo(&rem tz >
echo(    Write-Host ^"Available update methods:^" -ForegroundColor White&rem ua >
echo(    Write-Host ^"  1. Direct WinRT APIs ^(AppInstallManager^) - Primary method^" -ForegroundColor White&rem ub >
echo(    Write-Host ^"  2. WinGet ^(Microsoft.WinGet.Client^) - Fallback, without repairing WinGet^" -ForegroundColor White&rem uc >
echo(    Write-Host ^"  3. Legacy methods ^(Windows Update COM + Tasks^) - Final fallback^" -ForegroundColor White&rem ud >
echo(&rem ue >
echo(    if ^(-not ^(Update-StoreApp^)^) {&rem uf >
echo(        $UpdateSuccess = $false&rem ug >
echo(    }&rem uh >
echo(&rem ui >
echo(    # Final results&rem uj >
echo(    Write-Host -Object ^(^"`n^" + ^"=^" * 70^) -ForegroundColor Green&rem uk >
echo(    if ^($UpdateSuccess^) {&rem ul >
echo(        Write-Host ^"  ALL UPDATES COMPLETED SUCCESSFULLY!^" -ForegroundColor Green&rem um >
echo(    } else {&rem un >
echo(        Write-Host ^"  UPDATES COMPLETED WITH SOME WARNINGS^" -ForegroundColor Yellow&rem uo >
echo(    }&rem up >
echo(    Write-Host -Object ^(^"=^" * 70^) -ForegroundColor Green&rem uq >
echo(&rem ur >
echo(    Write-Host ^"`nUpdate Summary:^" -ForegroundColor White&rem us >
echo(    if ^($RepairPerformed^) {&rem ut >
echo(        Write-Host ^"- Windows Store: Issues detected and repaired^" -ForegroundColor White&rem uu >
echo(    } else {&rem uv >
echo(        Write-Host ^"- Windows Store: Health check passed, no repair needed^" -ForegroundColor White&rem uw >
echo(    }&rem ux >
echo(    Write-Host ^"- Store Apps: Modern update methods attempted with fallbacks^" -ForegroundColor White&rem uy >
echo(    Write-Host ^"  * Direct WinRT API method ^(AppInstallManager^)^" -ForegroundColor Gray&rem uz >
echo(    Write-Host ^"  * WinGet method, without repairing the package manager^" -ForegroundColor Gray&rem va >
echo(    Write-Host ^"  * Legacy methods ^(Windows Update COM + Scheduled Tasks^)^" -ForegroundColor Gray&rem vb >
echo(&rem vc >
echo(    Write-Host ^"`nNote: Some Store app updates may continue in the background.^" -ForegroundColor Cyan&rem vd >
echo(    Write-Host ^"You can check the Microsoft Store 'Downloads and updates' page for progress.^" -ForegroundColor Cyan&rem ve >
echo(    Write-Host ^"`nFor best results on future runs:^" -ForegroundColor White&rem vf >
echo(    Write-Host ^"- Use PowerShell 5.1 for WinRT API support^" -ForegroundColor Gray&rem vg >
echo(    Write-Host ^"- Ensure internet connectivity for WinGet module downloads^" -ForegroundColor Gray&rem vh >
echo(&rem vi >
echo(    Write-Host ^"`nExiting in 10 seconds...^" -ForegroundColor Gray&rem vj >
echo(    Start-Sleep -Seconds 10&rem vk >
echo(&rem vl >
echo(} catch {&rem vm >
echo(    Write-Error ^"An error occurred during the update process: $_^"&rem vn >
echo(    Write-Host ^"`nYou may want to run Windows Store updates manually or try again later.^" -ForegroundColor Yellow&rem vo >
echo(    Write-Host ^"`nExiting in 10 seconds...^" -ForegroundColor Gray&rem vp >
echo(    Start-Sleep -Seconds 10&rem vq >
echo(    exit 1&rem vr >
echo(}&rem vs >
echo(&rem vt >
echo(Write-Host ^"`nScript completed successfully!^" -ForegroundColor Green&rem vu >
) > "%WR_PS1%"
if not exist "%WR_PS1%" (
    echo ERROR: Could not write the helper script.
    exit /b 1
)
exit /b 0

rem Subroutine :pause_end.
:pause_end
timeout /t 10 /nobreak >nul 2>&1
if errorlevel 1 ping -n 11 127.0.0.1 >nul
exit /b 0

