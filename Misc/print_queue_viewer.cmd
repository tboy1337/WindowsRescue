@echo off
setlocal EnableExtensions DisableDelayedExpansion
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" >nul 2>&1
if errorlevel 1 (
    echo ERROR: Could not change to %SystemRoot%\System32.
    exit /b 1
)


if defined WINDOWSRESCUE_EXTRACT (
    set "WR_PS1=%WINDOWSRESCUE_EXTRACT%"
) else (
    set "WR_PS1=%TEMP%\windowsrescue_printqueue_%RANDOM%_%RANDOM%.ps1"
)
call :write_ps1
if errorlevel 1 exit /b 1
if defined WINDOWSRESCUE_EXTRACT exit /b 0

"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -File "%WR_PS1%"
set "RC=%ERRORLEVEL%"
del /f /q "%WR_PS1%" >nul 2>&1
call :pause_end
exit /b %RC%

:write_ps1
setlocal DisableDelayedExpansion
(
echo(^<#
echo(.SYNOPSIS
echo(    Interactive Printer Queue Viewer and Manager
echo(
echo(.DESCRIPTION
echo(    This script provides an interactive interface to view and manage print queues
echo(    for all available printers (both local and network^). Users can cancel individual
echo(    jobs or clear entire queues.
echo(
echo(.NOTES
echo(    - Requires PowerShell 5.0 or later
echo(    - May require administrator privileges for some operations
echo(    - Uses Write-Host intentionally for interactive UI display
echo(
echo(.AUTHOR
echo(    tboy1337
echo(
echo(.VERSION
echo(    2.0
echo(#^>
echo(
echo(#Requires -Version 5.0
echo(
echo(function Wait-ForUserKey {
echo(    try {
echo(        if ([Console]::IsInputRedirected^) { return }
echo(        [void][Console]::ReadKey($true^)
echo(    }
echo(    catch {
echo(        Write-Host 'Continuing without a key press.'
echo(    }
echo(}
echo(
echo(try {
echo(    Import-Module PrintManagement -ErrorAction Stop
echo(}
echo(catch {
echo(    Write-Host ^"Error: PrintManagement module is required but could not be loaded.^" -ForegroundColor Red
echo(    Write-Host $_.Exception.Message -ForegroundColor Yellow
echo(    exit 1
echo(}
echo(
echo(function Show-PrinterMenu {
echo(    ^<#
echo(    .SYNOPSIS
echo(        Displays a menu of available printers and allows user selection.
echo(
echo(    .DESCRIPTION
echo(        Retrieves all available printers (local and network^), displays them in a
echo(        numbered list, and prompts the user to select one.
echo(
echo(    .OUTPUTS
echo(        [Object] The selected printer object, or $null if user chooses to quit
echo(    #^>
echo(    [CmdletBinding(^)]
echo(    param(^)
echo(
echo(    try {
echo(        Clear-Host
echo(        Write-Host ^"=== Printer Queue Viewer ===^" -ForegroundColor Cyan
echo(        Write-Host
echo(
echo(        # Get all printers including network printers with error handling
echo(        Write-Verbose ^"Retrieving printer list...^"
echo(        $printers = @(Get-Printer -ErrorAction Stop ^| Sort-Object Name^)
echo(
echo(        if ($printers.Count -eq 0^) {
echo(            Write-Host ^"No printers found on this system.^" -ForegroundColor Yellow
echo(            Write-Host ^"Press any key to exit...^"
echo(            Wait-ForUserKey
echo(            return $null
echo(        }
echo(
echo(        # Display printer list with numbers
echo(        for ($i = 0; $i -lt $printers.Count; $i++^) {
echo(            $status = $printers[$i].PrinterStatus
echo(            $type = if ($printers[$i].Type -eq ^"Connection^"^) { ^"Network^" } else { ^"Local^" }
echo(            Write-Host (^"{0,3}^) {1,-40} [{2}] - {3}^" -f ($i + 1^), $printers[$i].Name, $type, $status^)
echo(        }
echo(
echo(        Write-Host
echo(        Write-Host ^"Q^) Quit^" -ForegroundColor Yellow
echo(        Write-Host
echo(
echo(        # Get user selection with validation
echo(        do {
echo(            $selection = Read-Host ^"Select a printer (1-$($printers.Count^) or Q to quit^)^"
echo(
echo(            if ([string]::IsNullOrWhiteSpace($selection^)^) {
echo(                Write-Host ^"Please enter a valid selection.^" -ForegroundColor Red
echo(                continue
echo(            }
echo(
echo(            if ($selection.ToUpper(^) -eq 'Q'^) {
echo(                return $null
echo(            }
echo(
echo(            $selectionInt = 0
echo(            if ($selection.Length -gt 9 -or -not [int]::TryParse($selection, [ref]$selectionInt^)^) {
echo(                Write-Host ^"Please enter a number between 1 and $($printers.Count^) or Q to quit.^" -ForegroundColor Red
echo(                continue
echo(            }
echo(            if ($selectionInt -lt 1 -or $selectionInt -gt $printers.Count^) {
echo(                Write-Host ^"Please enter a number between 1 and $($printers.Count^) or Q to quit.^" -ForegroundColor Red
echo(                continue
echo(            }
echo(
echo(            break
echo(        } while ($true^)
echo(
echo(        return $printers[$selectionInt - 1]
echo(    }
echo(    catch {
echo(        Write-Host ^"Error retrieving printers: $($_.Exception.Message^)^" -ForegroundColor Red
echo(        Write-Host ^"You may need administrator privileges to access printer information.^" -ForegroundColor Yellow
echo(        Write-Host ^"Press any key to exit...^"
echo(        Wait-ForUserKey
echo(        return $null
echo(    }
echo(}
echo(
echo(function Show-PrintQueue {
echo(    ^<#
echo(    .SYNOPSIS
echo(        Displays and manages the print queue for a specified printer.
echo(
echo(    .DESCRIPTION
echo(        Shows all pending print jobs for the selected printer and provides options
echo(        to cancel individual jobs, clear the entire queue, or refresh the display.
echo(
echo(    .PARAMETER Printer
echo(        The printer object for which to display the queue
echo(    #^>
echo(    [CmdletBinding(^)]
echo(    param (
echo(        [Parameter(Mandatory = $true^)]
echo(        [ValidateNotNull(^)]
echo(        $Printer
echo(    ^)
echo(
echo(    while ($true^) {
echo(        try {
echo(            Clear-Host
echo(            Write-Host ^"=== Print Queue for $($Printer.Name^) ===^" -ForegroundColor Cyan
echo(            Write-Host
echo(
echo(            # Get print jobs for the selected printer with error handling
echo(            Write-Verbose ^"Retrieving print jobs for printer: $($Printer.Name^)^"
echo(            $jobs = @(Get-PrintJob -PrinterName $Printer.Name -ErrorAction Stop ^| Sort-Object JobStatus, SubmittedTime^)
echo(
echo(            if ($jobs.Count -eq 0^) {
echo(                Write-Host ^"No jobs in queue^" -ForegroundColor Yellow
echo(                Write-Host
echo(                Write-Host ^"Options:^" -ForegroundColor Green
echo(                Write-Host ^"B^) Back to printer selection^"
echo(                Write-Host ^"Q^) Quit^"
echo(
echo(                $choice = Read-Host ^"Select an option^"
echo(                if ([string]::IsNullOrWhiteSpace($choice^)^) {
echo(                    Write-Host ^"Invalid option. Please select B or Q.^" -ForegroundColor Red
echo(                    Start-Sleep -Seconds 1
echo(                    continue
echo(                }
echo(                switch ($choice.ToUpper(^)^) {
echo(                    'B' { return }
echo(                    'Q' { exit 0 }
echo(                    default {
echo(                        Write-Host ^"Invalid option. Please select B or Q.^" -ForegroundColor Red
echo(                        Start-Sleep -Seconds 1
echo(                    }
echo(                }
echo(            }
echo(            else {
echo(                # Display all jobs with improved formatting
echo(                Write-Host ^"Current Jobs:^" -ForegroundColor Green
echo(                Write-Host (^"-^" * 80^)
echo(
echo(                for ($i = 0; $i -lt $jobs.Count; $i++^) {
echo(                    $job = $jobs[$i]
echo(                    Write-Host (^"{0,3}^) Job ID: {1}^" -f ($i + 1^), $job.JobId^)
echo(                    $docName = if ($job.DocumentName^) { $job.DocumentName } else { ^"Unknown^" }
echo(                    Write-Host (^"     Document: {0}^" -f $docName^)
echo(                    Write-Host (^"     Status: {0}^" -f $job.JobStatus^)
echo(                    Write-Host (^"     Submitted: {0}^" -f $job.SubmittedTime^)
echo(                    $pagesPrinted = if ($job.PagesPrinted^) { $job.PagesPrinted } else { 0 }
echo(                    Write-Host (^"     Pages Printed: {0}^" -f $pagesPrinted^)
echo(                    $totalPages = if ($job.TotalPages^) { $job.TotalPages } else { 0 }
echo(                    Write-Host (^"     Total Pages: {0}^" -f $totalPages^)
echo(                    if ($i -lt $jobs.Count - 1^) {
echo(                        Write-Host (^"-^" * 40^)
echo(                    }
echo(                }
echo(
echo(                Write-Host (^"-^" * 80^)
echo(                Write-Host
echo(                Write-Host ^"Options:^" -ForegroundColor Green
echo(                Write-Host ^"1-$($jobs.Count^)^) Cancel specific job^"
echo(                Write-Host ^"A^) Cancel ALL jobs^" -ForegroundColor Red
echo(                Write-Host ^"R^) Refresh queue^"
echo(                Write-Host ^"B^) Back to printer selection^"
echo(                Write-Host ^"Q^) Quit^"
echo(                Write-Host
echo(
echo(                $choice = Read-Host ^"Select an option^"
echo(
echo(                if ([string]::IsNullOrWhiteSpace($choice^)^) {
echo(                    Write-Host ^"Invalid option. Please select from the available choices.^" -ForegroundColor Red
echo(                    Start-Sleep -Seconds 1
echo(                    continue
echo(                }
echo(
echo(                switch ($choice.ToUpper(^)^) {
echo(                    { $_ -match '^^[0-9]+$' } {
echo(                        $jobNumber = 0
echo(                        if ($choice.Length -gt 9 -or -not [int]::TryParse($choice, [ref]$jobNumber^)^) {
echo(                            Write-Host ^"Invalid job number. Please select 1-$($jobs.Count^).^" -ForegroundColor Red
echo(                            Start-Sleep -Seconds 1
echo(                            continue
echo(                        }
echo(                        $jobIndex = $jobNumber - 1
echo(                        if ($jobIndex -ge 0 -and $jobIndex -lt $jobs.Count^) {
echo(                            $jobToCancel = $jobs[$jobIndex]  # Fixed typo: was $jobToCanel
echo(
echo(                            $cancelDocName = if ($jobToCancel.DocumentName^) { $jobToCancel.DocumentName } else { ^"Unknown Document^" }
echo(                            Write-Host ^"Cancelling job: $cancelDocName...^" -ForegroundColor Yellow
echo(                            try {
echo(                                Remove-PrintJob -InputObject $jobToCancel -ErrorAction Stop
echo(                                Write-Host ^"Job cancelled successfully!^" -ForegroundColor Green
echo(                            }
echo(                            catch {
echo(                                Write-Host ^"Error cancelling job: $($_.Exception.Message^)^" -ForegroundColor Red
echo(                                Write-Host ^"You may need administrator privileges to cancel print jobs.^" -ForegroundColor Yellow
echo(                            }
echo(                            Start-Sleep -Seconds 2
echo(                        }
echo(                        else {
echo(                            Write-Host ^"Invalid job number. Please select 1-$($jobs.Count^).^" -ForegroundColor Red
echo(                            Start-Sleep -Seconds 1
echo(                        }
echo(                    }
echo(                    'A' {
echo(                        Write-Host ^"Are you sure you want to cancel ALL $($jobs.Count^) jobs? (Y/N^)^" -ForegroundColor Red
echo(                        $confirm = Read-Host
echo(                        if ($confirm.ToUpper(^) -eq 'Y'^) {
echo(                            Write-Host ^"Cancelling all jobs...^" -ForegroundColor Yellow
echo(                            $cancelledCount = 0
echo(                            $errorCount = 0
echo(
echo(                            foreach ($job in $jobs^) {
echo(                                try {
echo(                                    Remove-PrintJob -InputObject $job -ErrorAction Stop
echo(                                    $cancelledCount++
echo(                                }
echo(                                catch {
echo(                                    $errorCount++
echo(                                    Write-Verbose ^"Failed to cancel job $($job.JobId^): $($_.Exception.Message^)^"
echo(                                }
echo(                            }
echo(
echo(                            if ($cancelledCount -gt 0^) {
echo(                                Write-Host ^"$cancelledCount job(s^) cancelled successfully!^" -ForegroundColor Green
echo(                            }
echo(                            if ($errorCount -gt 0^) {
echo(                                Write-Host ^"$errorCount job(s^) could not be cancelled.^" -ForegroundColor Red
echo(                                Write-Host ^"You may need administrator privileges to cancel some jobs.^" -ForegroundColor Yellow
echo(                            }
echo(                        }
echo(                        else {
echo(                            Write-Host ^"Operation cancelled.^" -ForegroundColor Yellow
echo(                        }
echo(                        Start-Sleep -Seconds 2
echo(                    }
echo(                    'R' {
echo(                        Write-Host ^"Refreshing queue...^" -ForegroundColor Yellow
echo(                        Start-Sleep -Seconds 1
echo(                        continue
echo(                    }
echo(                    'B' { return }
echo(                    'Q' { exit 0 }
echo(                    default {
echo(                        Write-Host ^"Invalid option. Please select from the available choices.^" -ForegroundColor Red
echo(                        Start-Sleep -Seconds 1
echo(                    }
echo(                }
echo(            }
echo(        }
echo(        catch {
echo(            Write-Host ^"Error accessing print queue: $($_.Exception.Message^)^" -ForegroundColor Red
echo(            Write-Host ^"The printer may be offline or inaccessible.^" -ForegroundColor Yellow
echo(            Write-Host
echo(            Write-Host ^"Press any key to return to printer selection...^"
echo(            Wait-ForUserKey
echo(            return
echo(        }
echo(    }
echo(}
echo(
echo(function Start-PrintQueueManager {
echo(    ^<#
echo(    .SYNOPSIS
echo(        Main script entry point that runs the printer queue management interface.
echo(
echo(    .DESCRIPTION
echo(        Continuously displays the printer selection menu and manages print queues
echo(        until the user chooses to exit.
echo(    #^>
echo(    [CmdletBinding(^)]
echo(    param(^)
echo(
echo(    # Check if running with sufficient privileges
echo(    $currentPrincipal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent(^)^)
echo(    $isAdmin = $currentPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator^)
echo(
echo(    if (-not $isAdmin^) {
echo(        Write-Host ^"Note: Some operations may require administrator privileges.^" -ForegroundColor Yellow
echo(        Write-Host ^"Consider running PowerShell as Administrator for full functionality.^" -ForegroundColor Yellow
echo(        Write-Host
echo(        Write-Host ^"Press any key to continue...^"
echo(        Wait-ForUserKey
echo(    }
echo(
echo(    # Main application loop
echo(    while ($true^) {
echo(        $selectedPrinter = Show-PrinterMenu
echo(        if ($null -eq $selectedPrinter^) {
echo(            break
echo(        }
echo(        Show-PrintQueue -Printer $selectedPrinter
echo(    }
echo(
echo(    Write-Host ^"Goodbye!^" -ForegroundColor Yellow
echo(}
echo(
echo(# Script execution starts here
echo(if ($MyInvocation.InvocationName -ne '.'^) {
echo(    # Only run if script is executed directly, not dot-sourced
echo(    Start-PrintQueueManager
echo(}
) > "%WR_PS1%"
if not exist "%WR_PS1%" (
    echo ERROR: Could not write the helper script.
    endlocal
    exit /b 1
)
endlocal
exit /b 0

:pause_end
timeout /t 10 /nobreak >nul 2>&1
if errorlevel 1 ping -n 11 127.0.0.1 >nul
exit /b 0

