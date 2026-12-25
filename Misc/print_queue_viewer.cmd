@echo off
rem Purpose: Inspect the print queue.
setlocal EnableExtensions DisableDelayedExpansion
set "ERRORLEVEL="
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" || exit /b 1
set "WR_SELF=%~f0"
if defined WINDOWSRESCUE_EXTRACT goto :extract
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
<#
.SYNOPSIS
    Interactive Printer Queue Viewer and Manager

.DESCRIPTION
    This script provides an interactive interface to view and manage print queues
    for all available printers (both local and network). Users can cancel individual
    jobs or clear entire queues.

.NOTES
    - Requires PowerShell 5.0 or later
    - May require administrator privileges for some operations
    - Uses Write-Host intentionally for interactive UI display

.AUTHOR
    tboy1337

.VERSION
    2.0
#>

#Requires -Version 5.0

function Wait-ForUserKey {
    try {
        if ([Console]::IsInputRedirected) { return }
        [void][Console]::ReadKey($true)
    }
    catch {
        Write-Host 'Continuing without a key press.'
    }
}

function Show-PrinterMenu {
    <#
    .SYNOPSIS
        Displays a menu of available printers and allows user selection.

    .DESCRIPTION
        Retrieves all available printers (local and network), displays them in a
        numbered list, and prompts the user to select one.

    .OUTPUTS
        [Object] The selected printer object, or $null if user chooses to quit
    #>
    [CmdletBinding()]
    param()

    try {
        Clear-Host
        Write-Host "=== Printer Queue Viewer ===" -ForegroundColor Cyan
        Write-Host

        # Get all printers including network printers with error handling
        Write-Verbose "Retrieving printer list..."
        $printers = @(Get-Printer -ErrorAction Stop | Sort-Object Name)

        if ($printers.Count -eq 0) {
            Write-Host "No printers found on this system." -ForegroundColor Yellow
            Write-Host "Press any key to exit..."
            Wait-ForUserKey
            return $null
        }

        # Display printer list with numbers
        for ($i = 0; $i -lt $printers.Count; $i++) {
            $status = $printers[$i].PrinterStatus
            $type = if ($printers[$i].Type -eq "Connection") { "Network" } else { "Local" }
            Write-Host ("{0,3}) {1,-40} [{2}] - {3}" -f ($i + 1), $printers[$i].Name, $type, $status)
        }

        Write-Host
        Write-Host "Q) Quit" -ForegroundColor Yellow
        Write-Host

        # Get user selection with validation
        do {
            $selection = Read-Host "Select a printer (1-$($printers.Count) or Q to quit)"

            if ([string]::IsNullOrWhiteSpace($selection)) {
                if ([Console]::IsInputRedirected) { return $null }
                Write-Host "Please enter a valid selection." -ForegroundColor Red
                continue
            }

            if ($selection.ToUpper() -eq 'Q') {
                return $null
            }

            $selectionInt = 0
            if ($selection.Length -gt 9 -or -not [int]::TryParse($selection, [ref]$selectionInt)) {
                Write-Host "Please enter a number between 1 and $($printers.Count) or Q to quit." -ForegroundColor Red
                continue
            }
            if ($selectionInt -lt 1 -or $selectionInt -gt $printers.Count) {
                Write-Host "Please enter a number between 1 and $($printers.Count) or Q to quit." -ForegroundColor Red
                continue
            }

            break
        } while ($true)

        return $printers[$selectionInt - 1]
    }
    catch {
        Write-Host "Error retrieving printers: $($_.Exception.Message)" -ForegroundColor Red
        Write-Host "The print spooler may be stopped, or printer information may be inaccessible." -ForegroundColor Yellow
        Write-Host "Press any key to exit..."
        Wait-ForUserKey
        $script:QueueError = $true
        return $null
    }
}

function Get-QueuedPrintJobById {
    <#
    .SYNOPSIS
        Returns the queued job with the given ID, if it is still present.
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        $Printer,
        [Parameter(Mandatory = $true)]
        $JobId
    )

    return @(Get-PrintJob -PrinterObject $Printer -ErrorAction Stop | Where-Object { $_.ID -eq $JobId })
}

function Show-PrintQueue {
    <#
    .SYNOPSIS
        Displays and manages the print queue for a specified printer.

    .DESCRIPTION
        Shows all pending print jobs for the selected printer and provides options
        to cancel individual jobs, clear the entire queue, or refresh the display.

    .PARAMETER Printer
        The printer object for which to display the queue
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        $Printer
    )

    while ($true) {
        try {
            Clear-Host
            Write-Host "=== Print Queue for $($Printer.Name) ===" -ForegroundColor Cyan
            Write-Host

            # Get print jobs for the selected printer with error handling
            Write-Verbose "Retrieving print jobs for printer: $($Printer.Name)"
            $jobs = @(Get-PrintJob -PrinterObject $Printer -ErrorAction Stop | Sort-Object JobStatus, SubmittedTime)

            if ($jobs.Count -eq 0) {
                Write-Host "No jobs in queue" -ForegroundColor Yellow
                Write-Host
                Write-Host "Options:" -ForegroundColor Green
                Write-Host "B) Back to printer selection"
                Write-Host "Q) Quit"

                $choice = Read-Host "Select an option"
                if ([string]::IsNullOrWhiteSpace($choice)) {
                    if ([Console]::IsInputRedirected) { return 'Quit' }
                    Write-Host "Invalid option. Please select B or Q." -ForegroundColor Red
                    Start-Sleep -Seconds 1
                    continue
                }
                switch ($choice.ToUpper()) {
                    'B' { return }
                    'Q' { return 'Quit' }
                    default {
                        Write-Host "Invalid option. Please select B or Q." -ForegroundColor Red
                        Start-Sleep -Seconds 1
                    }
                }
            }
            else {
                # Display all jobs with improved formatting
                Write-Host "Current Jobs:" -ForegroundColor Green
                Write-Host ("-" * 80)

                for ($i = 0; $i -lt $jobs.Count; $i++) {
                    $job = $jobs[$i]
                    Write-Host ("{0,3}) Job ID: {1}" -f ($i + 1), $job.ID)
                    $docName = if ($job.DocumentName) { $job.DocumentName } else { "Unknown" }
                    Write-Host ("     Document: {0}" -f $docName)
                    Write-Host ("     Status: {0}" -f $job.JobStatus)
                    Write-Host ("     Submitted: {0}" -f $job.SubmittedTime)
                    $pagesPrinted = if ($job.PagesPrinted) { $job.PagesPrinted } else { 0 }
                    Write-Host ("     Pages Printed: {0}" -f $pagesPrinted)
                    $totalPages = if ($job.TotalPages) { $job.TotalPages } else { 0 }
                    Write-Host ("     Total Pages: {0}" -f $totalPages)
                    if ($i -lt $jobs.Count - 1) {
                        Write-Host ("-" * 40)
                    }
                }

                Write-Host ("-" * 80)
                Write-Host
                Write-Host "Options:" -ForegroundColor Green
                Write-Host "1-$($jobs.Count)) Cancel specific job"
                Write-Host "A) Cancel ALL jobs" -ForegroundColor Red
                Write-Host "R) Refresh queue"
                Write-Host "B) Back to printer selection"
                Write-Host "Q) Quit"
                Write-Host

                $choice = Read-Host "Select an option"

                if ([string]::IsNullOrWhiteSpace($choice)) {
                    if ([Console]::IsInputRedirected) { return 'Quit' }
                    Write-Host "Invalid option. Please select from the available choices." -ForegroundColor Red
                    Start-Sleep -Seconds 1
                    continue
                }

                switch ($choice.ToUpper()) {
                    { $_ -match '^[0-9]+$' } {
                        $jobNumber = 0
                        if ($choice.Length -gt 9 -or -not [int]::TryParse($choice, [ref]$jobNumber)) {
                            Write-Host "Invalid job number. Please select 1-$($jobs.Count)." -ForegroundColor Red
                            Start-Sleep -Seconds 1
                            continue
                        }
                        $jobIndex = $jobNumber - 1
                        if ($jobIndex -ge 0 -and $jobIndex -lt $jobs.Count) {
                            $jobToCancel = $jobs[$jobIndex]

                            $cancelDocName = if ($jobToCancel.DocumentName) { $jobToCancel.DocumentName } else { "Unknown Document" }
                            if ((Read-Host "Cancel '$cancelDocName' on '$($Printer.Name)'? [y/N]") -ne 'y') {
                                Write-Host 'Operation cancelled.'
                                continue
                            }
                            try {
                                Remove-PrintJob -InputObject $jobToCancel -ErrorAction Stop
                                $stillQueued = @(Get-QueuedPrintJobById -Printer $Printer -JobId $jobToCancel.ID)
                                if ($stillQueued.Count -gt 0) {
                                    $script:QueueError = $true
                                    Write-Host ("Cancellation requested, but job {0} is still in the queue ({1})." -f $jobToCancel.ID, $stillQueued[0].JobStatus) -ForegroundColor Yellow
                                }
                                else {
                                    Write-Host "Job cancelled successfully!" -ForegroundColor Green
                                }
                            }
                            catch {
                                $script:QueueError = $true
                                Write-Host "Error cancelling job: $($_.Exception.Message)" -ForegroundColor Red
                                Write-Host "You may need administrator privileges to cancel print jobs." -ForegroundColor Yellow
                            }
                            Start-Sleep -Seconds 2
                        }
                        else {
                            Write-Host "Invalid job number. Please select 1-$($jobs.Count)." -ForegroundColor Red
                            Start-Sleep -Seconds 1
                        }
                    }
                    'A' {
                        Write-Host "Are you sure you want to cancel ALL $($jobs.Count) jobs? (Y/N)" -ForegroundColor Red
                        $confirm = Read-Host
                        if ($confirm -eq 'Y') {
                            Write-Host "Cancelling all jobs..." -ForegroundColor Yellow
                            $errorCount = 0

                            foreach ($job in $jobs) {
                                try {
                                    Remove-PrintJob -InputObject $job -ErrorAction Stop
                                }
                                catch {
                                    $script:QueueError = $true
                                    $errorCount++
                                    Write-Host "Failed to cancel job $($job.ID): $($_.Exception.Message)" -ForegroundColor Red
                                }
                            }

                            $remainingJobs = @()
                            $queueVerified = $false
                            try {
                                $remainingIds = @($jobs | ForEach-Object { $_.ID })
                                $remainingJobs = @(Get-PrintJob -PrinterObject $Printer -ErrorAction Stop | Where-Object { $remainingIds -contains $_.ID })
                                $queueVerified = $true
                            }
                            catch {
                                $script:QueueError = $true
                                Write-Host "Error verifying cancelled jobs: $($_.Exception.Message)" -ForegroundColor Red
                            }
                            if ($queueVerified) {
                                $removedCount = $jobs.Count - $remainingJobs.Count
                                if ($removedCount -gt 0 -and $remainingJobs.Count -eq 0 -and $errorCount -eq 0) {
                                    Write-Host "$removedCount job(s) cancelled successfully!" -ForegroundColor Green
                                }
                                elseif ($removedCount -gt 0) {
                                    Write-Host "$removedCount job(s) left the queue." -ForegroundColor Green
                                }
                                if ($remainingJobs.Count -gt 0) {
                                    $script:QueueError = $true
                                    Write-Host ("{0} job(s) still in the queue after cancellation." -f $remainingJobs.Count) -ForegroundColor Yellow
                                }
                            }
                            if ($errorCount -gt 0) {
                                Write-Host "$errorCount job(s) could not be cancelled." -ForegroundColor Red
                                Write-Host "You may need administrator privileges to cancel some jobs." -ForegroundColor Yellow
                            }
                        }
                        else {
                            Write-Host "Operation cancelled." -ForegroundColor Yellow
                        }
                        Start-Sleep -Seconds 2
                    }
                    'R' {
                        Write-Host "Refreshing queue..." -ForegroundColor Yellow
                        Start-Sleep -Seconds 1
                        continue
                    }
                    'B' { return }
                    'Q' { return 'Quit' }
                    default {
                        Write-Host "Invalid option. Please select from the available choices." -ForegroundColor Red
                        Start-Sleep -Seconds 1
                    }
                }
            }
        }
        catch {
            $script:QueueError = $true
            Write-Host "Error accessing print queue: $($_.Exception.Message)" -ForegroundColor Red
            Write-Host "The printer may be offline or inaccessible." -ForegroundColor Yellow
            Write-Host
            Write-Host "Press any key to return to printer selection..."
            Wait-ForUserKey
            return
        }
    }
}

function Start-PrintQueueManager {
    <#
    .SYNOPSIS
        Main script entry point that runs the printer queue management interface.

    .DESCRIPTION
        Continuously displays the printer selection menu and manages print queues
        until the user chooses to exit.
    #>
    [CmdletBinding()]
    param()

    # Check if running with sufficient privileges
    $currentPrincipal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    $isAdmin = $currentPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

    if (-not $isAdmin) {
        Write-Host "Note: Some operations may require administrator privileges." -ForegroundColor Yellow
        Write-Host "Consider running PowerShell as Administrator for full functionality." -ForegroundColor Yellow
        Write-Host
        Write-Host "Press any key to continue..."
        Wait-ForUserKey
    }

    # Main application loop
    while ($true) {
        $selectedPrinter = Show-PrinterMenu
        if ($null -eq $selectedPrinter) {
            break
        }
        if ((Show-PrintQueue -Printer $selectedPrinter) -eq 'Quit') { break }
    }

    if (-not $script:QueueError) {
        Write-Host "Goodbye!" -ForegroundColor Yellow
    }
}

# Script execution starts here
if ($MyInvocation.InvocationName -ne '.') {
    $script:QueueError = $false
    try {
        Import-Module PrintManagement -ErrorAction Stop
    }
    catch {
        Write-Host "Error loading PrintManagement: $($_.Exception.Message)" -ForegroundColor Red
        $script:QueueError = $true
    }
    if (-not $script:QueueError) {
        Start-PrintQueueManager
    }
    if ($script:QueueError) { exit 1 }
}
