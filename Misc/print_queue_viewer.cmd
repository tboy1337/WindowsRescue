@echo off
rem Purpose: show and manage print queues.

setlocal EnableExtensions DisableDelayedExpansion
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" >nul 2>&1
if errorlevel 1 (
    echo ERROR: Could not change to %SystemRoot%\System32.
    exit /b 1
)


if not defined WINDOWSRESCUE_EXTRACT set "WINDOWSRESCUE_EXTRACT="
    set "WR_RAND=%RANDOM%"
    set "WR_PS1=%TEMP%\windowsrescue_printqueue_%WR_RAND%_%RANDOM%.ps1"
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
echo(^<#&rem a >
echo(.SYNOPSIS&rem b >
echo(    Interactive Printer Queue Viewer and Manager&rem c >
echo(&rem d >
echo(.DESCRIPTION&rem e >
echo(    This script provides an interactive interface to view and manage print queues&rem f >
echo(    for all available printers ^(both local and network^). Users can cancel individual&rem g >
echo(    jobs or clear entire queues.&rem h >
echo(&rem i >
echo(.NOTES&rem j >
echo(    - Requires PowerShell 5.0 or later&rem k >
echo(    - May require administrator privileges for some operations&rem l >
echo(    - Uses Write-Host intentionally for interactive UI display&rem m >
echo(&rem n >
echo(.AUTHOR&rem o >
echo(    tboy1337&rem p >
echo(&rem q >
echo(.VERSION&rem r >
echo(    2.0&rem s >
echo(#^>
echo(&rem t >
echo(#Requires -Version 5.0&rem u >
echo(&rem v >
echo(function Wait-ForUserKey {&rem w >
echo(    try {&rem x >
echo(        if ^([Console]::IsInputRedirected^) { return }&rem y >
echo(        [void][Console]::ReadKey^($true^)&rem z >
echo(    }&rem aa >
echo(    catch {&rem ab >
echo(        Write-Host 'Continuing without a key press.'&rem ac >
echo(    }&rem ad >
echo(}&rem ae >
echo(&rem af >
echo(try {&rem ag >
echo(    Import-Module PrintManagement -ErrorAction Stop&rem ah >
echo(}&rem ai >
echo(catch {&rem aj >
echo(    Write-Host ^"Error: PrintManagement module is required but could not be loaded.^" -ForegroundColor Red&rem ak >
echo(    Write-Host $_.Exception.Message -ForegroundColor Yellow&rem al >
echo(    exit 1&rem am >
echo(}&rem an >
echo(&rem ao >
echo(function Show-PrinterMenu {&rem ap >
echo(    ^<#&rem aq >
echo(    .SYNOPSIS&rem ar >
echo(        Displays a menu of available printers and allows user selection.&rem as >
echo(&rem at >
echo(    .DESCRIPTION&rem au >
echo(        Retrieves all available printers ^(local and network^), displays them in a&rem av >
echo(        numbered list, and prompts the user to select one.&rem aw >
echo(&rem ax >
echo(    .OUTPUTS&rem ay >
echo(        [Object] The selected printer object, or $null if user chooses to quit&rem az >
echo(    #^>
echo(    [CmdletBinding^(^)]&rem ba >
echo(    param^(^)&rem bb >
echo(&rem bc >
echo(    try {&rem bd >
echo(        Clear-Host&rem be >
echo(        Write-Host ^"=== Printer Queue Viewer ===^" -ForegroundColor Cyan&rem bf >
echo(        Write-Host&rem bg >
echo(&rem bh >
echo(        # Get all printers including network printers with error handling&rem bi >
echo(        Write-Verbose ^"Retrieving printer list...^"&rem bj >
echo(        $printers = @^(Get-Printer -ErrorAction Stop ^| Sort-Object Name^)&rem bk >
echo(&rem bl >
echo(        if ^($printers.Count -eq 0^) {&rem bm >
echo(            Write-Host ^"No printers found on this system.^" -ForegroundColor Yellow&rem bn >
echo(            Write-Host ^"Press any key to exit...^"&rem bo >
echo(            Wait-ForUserKey&rem bp >
echo(            return $null&rem bq >
echo(        }&rem br >
echo(&rem bs >
echo(        # Display printer list with numbers&rem bt >
echo(        for ^($i = 0; $i -lt $printers.Count; $i++^) {&rem bu >
echo(            $status = $printers[$i].PrinterStatus&rem bv >
echo(            $type = if ^($printers[$i].Type -eq ^"Connection^"^) { ^"Network^" } else { ^"Local^" }&rem bw >
echo(            Write-Host ^(^"{0,3}^) {1,-40} [{2}] - {3}^" -f ^($i + 1^), $printers[$i].Name, $type, $status^)&rem bx >
echo(        }&rem by >
echo(&rem bz >
echo(        Write-Host&rem ca >
echo(        Write-Host ^"Q^) Quit^" -ForegroundColor Yellow&rem cb >
echo(        Write-Host&rem cc >
echo(&rem cd >
echo(        # Get user selection with validation&rem ce >
echo(        do {&rem cf >
echo(            $selection = Read-Host ^"Select a printer ^(1-$^($printers.Count^) or Q to quit^)^"&rem cg >
echo(&rem ch >
echo(            if ^([string]::IsNullOrWhiteSpace^($selection^)^) {&rem ci >
echo(                Write-Host ^"Please enter a valid selection.^" -ForegroundColor Red&rem cj >
echo(                continue&rem ck >
echo(            }&rem cl >
echo(&rem cm >
echo(            if ^($selection.ToUpper^(^) -eq 'Q'^) {&rem cn >
echo(                return $null&rem co >
echo(            }&rem cp >
echo(&rem cq >
echo(            $selectionInt = 0&rem cr >
echo(            if ^($selection.Length -gt 9 -or -not [int]::TryParse^($selection, [ref]$selectionInt^)^) {&rem cs >
echo(                Write-Host ^"Please enter a number between 1 and $^($printers.Count^) or Q to quit.^" -ForegroundColor Red&rem ct >
echo(                continue&rem cu >
echo(            }&rem cv >
echo(            if ^($selectionInt -lt 1 -or $selectionInt -gt $printers.Count^) {&rem cw >
echo(                Write-Host ^"Please enter a number between 1 and $^($printers.Count^) or Q to quit.^" -ForegroundColor Red&rem cx >
echo(                continue&rem cy >
echo(            }&rem cz >
echo(&rem da >
echo(            break&rem db >
echo(        } while ^($true^)&rem dc >
echo(&rem dd >
echo(        return $printers[$selectionInt - 1]&rem de >
echo(    }&rem df >
echo(    catch {&rem dg >
echo(        Write-Host ^"Error retrieving printers: $^($_.Exception.Message^)^" -ForegroundColor Red&rem dh >
echo(        Write-Host ^"You may need administrator privileges to access printer information.^" -ForegroundColor Yellow&rem di >
echo(        Write-Host ^"Press any key to exit...^"&rem dj >
echo(        Wait-ForUserKey&rem dk >
echo(        return $null&rem dl >
echo(    }&rem dm >
echo(}&rem dn >
echo(&rem do >
echo(function Show-PrintQueue {&rem dp >
echo(    ^<#&rem dq >
echo(    .SYNOPSIS&rem dr >
echo(        Displays and manages the print queue for a specified printer.&rem ds >
echo(&rem dt >
echo(    .DESCRIPTION&rem du >
echo(        Shows all pending print jobs for the selected printer and provides options&rem dv >
echo(        to cancel individual jobs, clear the entire queue, or refresh the display.&rem dw >
echo(&rem dx >
echo(    .PARAMETER Printer&rem dy >
echo(        The printer object for which to display the queue&rem dz >
echo(    #^>
echo(    [CmdletBinding^(^)]&rem ea >
echo(    param ^(&rem eb >
echo(        [Parameter^(Mandatory = $true^)]&rem ec >
echo(        [ValidateNotNull^(^)]&rem ed >
echo(        $Printer&rem ee >
echo(    ^)&rem ef >
echo(&rem eg >
echo(    while ^($true^) {&rem eh >
echo(        try {&rem ei >
echo(            Clear-Host&rem ej >
echo(            Write-Host ^"=== Print Queue for $^($Printer.Name^) ===^" -ForegroundColor Cyan&rem ek >
echo(            Write-Host&rem el >
echo(&rem em >
echo(            # Get print jobs for the selected printer with error handling&rem en >
echo(            Write-Verbose ^"Retrieving print jobs for printer: $^($Printer.Name^)^"&rem eo >
echo(            $jobs = @^(Get-PrintJob -PrinterName $Printer.Name -ErrorAction Stop ^| Sort-Object JobStatus, SubmittedTime^)&rem ep >
echo(&rem eq >
echo(            if ^($jobs.Count -eq 0^) {&rem er >
echo(                Write-Host ^"No jobs in queue^" -ForegroundColor Yellow&rem es >
echo(                Write-Host&rem et >
echo(                Write-Host ^"Options:^" -ForegroundColor Green&rem eu >
echo(                Write-Host ^"B^) Back to printer selection^"&rem ev >
echo(                Write-Host ^"Q^) Quit^"&rem ew >
echo(&rem ex >
echo(                $choice = Read-Host ^"Select an option^"&rem ey >
echo(                if ^([string]::IsNullOrWhiteSpace^($choice^)^) {&rem ez >
echo(                    Write-Host ^"Invalid option. Please select B or Q.^" -ForegroundColor Red&rem fa >
echo(                    Start-Sleep -Seconds 1&rem fb >
echo(                    continue&rem fc >
echo(                }&rem fd >
echo(                switch ^($choice.ToUpper^(^)^) {&rem fe >
echo(                    'B' { return }&rem ff >
echo(                    'Q' { exit 0 }&rem fg >
echo(                    default {&rem fh >
echo(                        Write-Host ^"Invalid option. Please select B or Q.^" -ForegroundColor Red&rem fi >
echo(                        Start-Sleep -Seconds 1&rem fj >
echo(                    }&rem fk >
echo(                }&rem fl >
echo(            }&rem fm >
echo(            else {&rem fn >
echo(                # Display all jobs with improved formatting&rem fo >
echo(                Write-Host ^"Current Jobs:^" -ForegroundColor Green&rem fp >
echo(                Write-Host ^(^"-^" * 80^)&rem fq >
echo(&rem fr >
echo(                for ^($i = 0; $i -lt $jobs.Count; $i++^) {&rem fs >
echo(                    $job = $jobs[$i]&rem ft >
echo(                    Write-Host ^(^"{0,3}^) Job ID: {1}^" -f ^($i + 1^), $job.JobId^)&rem fu >
echo(                    $docName = if ^($job.DocumentName^) { $job.DocumentName } else { ^"Unknown^" }&rem fv >
echo(                    Write-Host ^(^"     Document: {0}^" -f $docName^)&rem fw >
echo(                    Write-Host ^(^"     Status: {0}^" -f $job.JobStatus^)&rem fx >
echo(                    Write-Host ^(^"     Submitted: {0}^" -f $job.SubmittedTime^)&rem fy >
echo(                    $pagesPrinted = if ^($job.PagesPrinted^) { $job.PagesPrinted } else { 0 }&rem fz >
echo(                    Write-Host ^(^"     Pages Printed: {0}^" -f $pagesPrinted^)&rem ga >
echo(                    $totalPages = if ^($job.TotalPages^) { $job.TotalPages } else { 0 }&rem gb >
echo(                    Write-Host ^(^"     Total Pages: {0}^" -f $totalPages^)&rem gc >
echo(                    if ^($i -lt $jobs.Count - 1^) {&rem gd >
echo(                        Write-Host ^(^"-^" * 40^)&rem ge >
echo(                    }&rem gf >
echo(                }&rem gg >
echo(&rem gh >
echo(                Write-Host ^(^"-^" * 80^)&rem gi >
echo(                Write-Host&rem gj >
echo(                Write-Host ^"Options:^" -ForegroundColor Green&rem gk >
echo(                Write-Host ^"1-$^($jobs.Count^)^) Cancel specific job^"&rem gl >
echo(                Write-Host ^"A^) Cancel ALL jobs^" -ForegroundColor Red&rem gm >
echo(                Write-Host ^"R^) Refresh queue^"&rem gn >
echo(                Write-Host ^"B^) Back to printer selection^"&rem go >
echo(                Write-Host ^"Q^) Quit^"&rem gp >
echo(                Write-Host&rem gq >
echo(&rem gr >
echo(                $choice = Read-Host ^"Select an option^"&rem gs >
echo(&rem gt >
echo(                if ^([string]::IsNullOrWhiteSpace^($choice^)^) {&rem gu >
echo(                    Write-Host ^"Invalid option. Please select from the available choices.^" -ForegroundColor Red&rem gv >
echo(                    Start-Sleep -Seconds 1&rem gw >
echo(                    continue&rem gx >
echo(                }&rem gy >
echo(&rem gz >
echo(                switch ^($choice.ToUpper^(^)^) {&rem ha >
echo(                    { $_ -match '^^[0-9]+$' } {&rem hb >
echo(                        $jobNumber = 0&rem hc >
echo(                        if ^($choice.Length -gt 9 -or -not [int]::TryParse^($choice, [ref]$jobNumber^)^) {&rem hd >
echo(                            Write-Host ^"Invalid job number. Please select 1-$^($jobs.Count^).^" -ForegroundColor Red&rem he >
echo(                            Start-Sleep -Seconds 1&rem hf >
echo(                            continue&rem hg >
echo(                        }&rem hh >
echo(                        $jobIndex = $jobNumber - 1&rem hi >
echo(                        if ^($jobIndex -ge 0 -and $jobIndex -lt $jobs.Count^) {&rem hj >
echo(                            $jobToCancel = $jobs[$jobIndex]  # Fixed typo: was $jobToCanel&rem hk >
echo(&rem hl >
echo(                            $cancelDocName = if ^($jobToCancel.DocumentName^) { $jobToCancel.DocumentName } else { ^"Unknown Document^" }&rem hm >
echo(                            Write-Host ^"Cancelling job: $cancelDocName...^" -ForegroundColor Yellow&rem hn >
echo(                            try {&rem ho >
echo(                                Remove-PrintJob -InputObject $jobToCancel -ErrorAction Stop&rem hp >
echo(                                Write-Host ^"Job cancelled successfully!^" -ForegroundColor Green&rem hq >
echo(                            }&rem hr >
echo(                            catch {&rem hs >
echo(                                Write-Host ^"Error cancelling job: $^($_.Exception.Message^)^" -ForegroundColor Red&rem ht >
echo(                                Write-Host ^"You may need administrator privileges to cancel print jobs.^" -ForegroundColor Yellow&rem hu >
echo(                            }&rem hv >
echo(                            Start-Sleep -Seconds 2&rem hw >
echo(                        }&rem hx >
echo(                        else {&rem hy >
echo(                            Write-Host ^"Invalid job number. Please select 1-$^($jobs.Count^).^" -ForegroundColor Red&rem hz >
echo(                            Start-Sleep -Seconds 1&rem ia >
echo(                        }&rem ib >
echo(                    }&rem ic >
echo(                    'A' {&rem id >
echo(                        Write-Host ^"Are you sure you want to cancel ALL $^($jobs.Count^) jobs? ^(Y/N^)^" -ForegroundColor Red&rem ie >
echo(                        $confirm = Read-Host&rem if >
echo(                        if ^($confirm.ToUpper^(^) -eq 'Y'^) {&rem ig >
echo(                            Write-Host ^"Cancelling all jobs...^" -ForegroundColor Yellow&rem ih >
echo(                            $cancelledCount = 0&rem ii >
echo(                            $errorCount = 0&rem ij >
echo(&rem ik >
echo(                            foreach ^($job in $jobs^) {&rem il >
echo(                                try {&rem im >
echo(                                    Remove-PrintJob -InputObject $job -ErrorAction Stop&rem in >
echo(                                    $cancelledCount++&rem io >
echo(                                }&rem ip >
echo(                                catch {&rem iq >
echo(                                    $errorCount++&rem ir >
echo(                                    Write-Verbose ^"Failed to cancel job $^($job.JobId^): $^($_.Exception.Message^)^"&rem is >
echo(                                }&rem it >
echo(                            }&rem iu >
echo(&rem iv >
echo(                            if ^($cancelledCount -gt 0^) {&rem iw >
echo(                                Write-Host ^"$cancelledCount job^(s^) cancelled successfully!^" -ForegroundColor Green&rem ix >
echo(                            }&rem iy >
echo(                            if ^($errorCount -gt 0^) {&rem iz >
echo(                                Write-Host ^"$errorCount job^(s^) could not be cancelled.^" -ForegroundColor Red&rem ja >
echo(                                Write-Host ^"You may need administrator privileges to cancel some jobs.^" -ForegroundColor Yellow&rem jb >
echo(                            }&rem jc >
echo(                        }&rem jd >
echo(                        else {&rem je >
echo(                            Write-Host ^"Operation cancelled.^" -ForegroundColor Yellow&rem jf >
echo(                        }&rem jg >
echo(                        Start-Sleep -Seconds 2&rem jh >
echo(                    }&rem ji >
echo(                    'R' {&rem jj >
echo(                        Write-Host ^"Refreshing queue...^" -ForegroundColor Yellow&rem jk >
echo(                        Start-Sleep -Seconds 1&rem jl >
echo(                        continue&rem jm >
echo(                    }&rem jn >
echo(                    'B' { return }&rem jo >
echo(                    'Q' { exit 0 }&rem jp >
echo(                    default {&rem jq >
echo(                        Write-Host ^"Invalid option. Please select from the available choices.^" -ForegroundColor Red&rem jr >
echo(                        Start-Sleep -Seconds 1&rem js >
echo(                    }&rem jt >
echo(                }&rem ju >
echo(            }&rem jv >
echo(        }&rem jw >
echo(        catch {&rem jx >
echo(            Write-Host ^"Error accessing print queue: $^($_.Exception.Message^)^" -ForegroundColor Red&rem jy >
echo(            Write-Host ^"The printer may be offline or inaccessible.^" -ForegroundColor Yellow&rem jz >
echo(            Write-Host&rem ka >
echo(            Write-Host ^"Press any key to return to printer selection...^"&rem kb >
echo(            Wait-ForUserKey&rem kc >
echo(            return&rem kd >
echo(        }&rem ke >
echo(    }&rem kf >
echo(}&rem kg >
echo(&rem kh >
echo(function Start-PrintQueueManager {&rem ki >
echo(    ^<#&rem kj >
echo(    .SYNOPSIS&rem kk >
echo(        Main script entry point that runs the printer queue management interface.&rem kl >
echo(&rem km >
echo(    .DESCRIPTION&rem kn >
echo(        Continuously displays the printer selection menu and manages print queues&rem ko >
echo(        until the user chooses to exit.&rem kp >
echo(    #^>
echo(    [CmdletBinding^(^)]&rem kq >
echo(    param^(^)&rem kr >
echo(&rem ks >
echo(    # Check if running with sufficient privileges&rem kt >
echo(    $currentPrincipal = New-Object Security.Principal.WindowsPrincipal^([Security.Principal.WindowsIdentity]::GetCurrent^(^)^)&rem ku >
echo(    $isAdmin = $currentPrincipal.IsInRole^([Security.Principal.WindowsBuiltInRole]::Administrator^)&rem kv >
echo(&rem kw >
echo(    if ^(-not $isAdmin^) {&rem kx >
echo(        Write-Host ^"Note: Some operations may require administrator privileges.^" -ForegroundColor Yellow&rem ky >
echo(        Write-Host ^"Consider running PowerShell as Administrator for full functionality.^" -ForegroundColor Yellow&rem kz >
echo(        Write-Host&rem la >
echo(        Write-Host ^"Press any key to continue...^"&rem lb >
echo(        Wait-ForUserKey&rem lc >
echo(    }&rem ld >
echo(&rem le >
echo(    # Main application loop&rem lf >
echo(    while ^($true^) {&rem lg >
echo(        $selectedPrinter = Show-PrinterMenu&rem lh >
echo(        if ^($null -eq $selectedPrinter^) {&rem li >
echo(            break&rem lj >
echo(        }&rem lk >
echo(        Show-PrintQueue -Printer $selectedPrinter&rem ll >
echo(    }&rem lm >
echo(&rem ln >
echo(    Write-Host ^"Goodbye!^" -ForegroundColor Yellow&rem lo >
echo(}&rem lp >
echo(&rem lq >
echo(# Script execution starts here&rem lr >
echo(if ^($MyInvocation.InvocationName -ne '.'^) {&rem ls >
echo(    # Only run if script is executed directly, not dot-sourced&rem lt >
echo(    Start-PrintQueueManager&rem lu >
echo(}&rem lv >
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

