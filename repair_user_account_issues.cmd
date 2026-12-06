@echo off
rem Purpose: report disabled accounts and missing profile folders.

setlocal EnableExtensions DisableDelayedExpansion
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" >nul 2>&1
if errorlevel 1 (
    echo ERROR: Could not change to %SystemRoot%\System32.
    exit /b 1
)

if defined WINDOWSRESCUE_EXTRACT goto :admin_ok
fltmc >nul 2>&1
if not errorlevel 1 goto :admin_ok
net session >nul 2>&1
if not errorlevel 1 goto :admin_ok
echo This script requires administrator privileges.
echo Right-click it and select "Run as administrator".
call :pause_end
exit /b 1

:admin_ok


if not defined WINDOWSRESCUE_EXTRACT set "WINDOWSRESCUE_EXTRACT="
    set "WR_RAND=%RANDOM%"
    set "WR_PS1=%TEMP%\windowsrescue_user_accounts_%WR_RAND%_%RANDOM%.ps1"
    if defined WINDOWSRESCUE_EXTRACT set "WR_PS1=%WINDOWSRESCUE_EXTRACT%"
call :write_ps1
if errorlevel 1 exit /b 1
if defined WINDOWSRESCUE_EXTRACT exit /b 0

"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "%WR_PS1%"
set "RC=%ERRORLEVEL%"
del /f /q "%WR_PS1%" >nul 2>&1
if errorlevel 1 echo Warning: the previous command failed.
call :pause_end
exit /b %RC%

rem Subroutine :write_ps1.
:write_ps1
(
echo(# Report local account and profile problems. The only change this script makes&rem a >
echo(# is starting the User Profile service when it is stopped.&rem b >
echo($ErrorActionPreference = 'Stop'&rem c >
echo(&rem d >
echo(function Start-RescueLog {&rem e >
echo(    $dir = Join-Path $env:SystemRoot 'Logs\WindowsRescue'&rem f >
echo(    if ^(-not ^(Test-Path -LiteralPath $dir^)^) {&rem g >
echo(        New-Item -ItemType Directory -Path $dir -Force ^| Out-Null&rem h >
echo(    }&rem i >
echo(    $acl = New-Object System.Security.AccessControl.DirectorySecurity&rem j >
echo(    $acl.SetAccessRuleProtection^($true, $false^)&rem k >
echo(    $inherit = [System.Security.AccessControl.InheritanceFlags]'ContainerInherit,ObjectInherit'&rem l >
echo(    $none = [System.Security.AccessControl.PropagationFlags]::None&rem m >
echo(    $allow = [System.Security.AccessControl.AccessControlType]::Allow&rem n >
echo(    $rights = [System.Security.AccessControl.FileSystemRights]::FullControl&rem o >
echo(    foreach ^($sid in @^('S-1-5-18', 'S-1-5-32-544'^)^) {&rem p >
echo(        $id = New-Object System.Security.Principal.SecurityIdentifier $sid&rem q >
echo(        $rule = New-Object System.Security.AccessControl.FileSystemAccessRule^($id, $rights, $inherit, $none, $allow^)&rem r >
echo(        $acl.AddAccessRule^($rule^)&rem s >
echo(    }&rem t >
echo(    try {&rem u >
echo(        Set-Acl -LiteralPath $dir -AclObject $acl&rem v >
echo(    }&rem w >
echo(    catch {&rem x >
echo(        Write-Host ^(^"WARNING: Could not restrict the log folder: {0}^" -f $_.Exception.Message^)&rem y >
echo(    }&rem z >
echo(    $script:RescueLog = Join-Path $dir ^('user_accounts_{0}.log' -f ^(Get-Date -Format 'yyyyMMdd_HHmmss'^)^)&rem aa >
echo(}&rem ab >
echo(&rem ac >
echo(function Write-RescueLog {&rem ad >
echo(    param^(&rem ae >
echo(        [Parameter^(Mandatory^)][string]$Level,&rem af >
echo(        [Parameter^(Mandatory^)][string]$Message&rem ag >
echo(    ^)&rem ah >
echo(    $line = '{0} [{1}] {2}' -f ^(Get-Date -Format 'yyyy-MM-dd HH:mm:ss'^), $Level, $Message&rem ai >
echo(    Write-Host $line&rem aj >
echo(    if ^($script:RescueLog^) {&rem ak >
echo(        Add-Content -LiteralPath $script:RescueLog -Value $line -Encoding UTF8&rem al >
echo(    }&rem am >
echo(}&rem an >
echo(&rem ao >
echo(Start-RescueLog&rem ap >
echo($failed = $false&rem aq >
echo(Write-RescueLog -Level 'INFO' -Message 'User account check started. Disabled accounts are listed and left disabled. Profiles are not deleted.'&rem ar >
echo(&rem as >
echo(try {&rem at >
echo(    $profileService = Get-Service -Name 'ProfSvc' -ErrorAction Stop&rem au >
echo(    if ^($profileService.Status -eq 'Running'^) {&rem av >
echo(        Write-RescueLog -Level 'OK' -Message 'User Profile service is running.'&rem aw >
echo(    }&rem ax >
echo(    else {&rem ay >
echo(        Write-RescueLog -Level 'INFO' -Message 'User Profile service is stopped. Starting it.'&rem az >
echo(        Start-Service -Name 'ProfSvc' -ErrorAction Stop&rem ba >
echo(        $profileService.Refresh^(^)&rem bb >
echo(        if ^(^(Get-Service -Name 'ProfSvc'^).Status -ne 'Running'^) {&rem bc >
echo(            throw 'User Profile service did not reach Running.'&rem bd >
echo(        }&rem be >
echo(        Write-RescueLog -Level 'OK' -Message 'User Profile service started.'&rem bf >
echo(    }&rem bg >
echo(}&rem bh >
echo(catch {&rem bi >
echo(    $failed = $true&rem bj >
echo(    Write-RescueLog -Level 'ERROR' -Message ^(^"User Profile service check failed: {0}^" -f $_.Exception.Message^)&rem bk >
echo(}&rem bl >
echo(&rem bm >
echo(try {&rem bn >
echo(    $users = @^(Get-LocalUser -ErrorAction Stop^)&rem bo >
echo(    $disabled = @^($users ^| Where-Object { -not $_.Enabled }^)&rem bp >
echo(    if ^($disabled.Count -eq 0^) {&rem bq >
echo(        Write-RescueLog -Level 'OK' -Message 'No disabled local accounts.'&rem br >
echo(    }&rem bs >
echo(    else {&rem bt >
echo(        foreach ^($account in $disabled^) {&rem bu >
echo(            Write-RescueLog -Level 'INFO' -Message ^(^"Disabled account left unchanged: {0} ^({1}^)^" -f $account.Name, $account.SID.Value^)&rem bv >
echo(        }&rem bw >
echo(    }&rem bx >
echo(}&rem by >
echo(catch {&rem bz >
echo(    $failed = $true&rem ca >
echo(    Write-RescueLog -Level 'ERROR' -Message ^(^"Could not list local accounts: {0}^" -f $_.Exception.Message^)&rem cb >
echo(}&rem cc >
echo(&rem cd >
echo(try {&rem ce >
echo(    $profiles = @^(Get-CimInstance -ClassName Win32_UserProfile -ErrorAction Stop^)&rem cf >
echo(    $missing = 0&rem cg >
echo(    foreach ^($userProfile in $profiles^) {&rem ch >
echo(        $path = [string]$userProfile.LocalPath&rem ci >
echo(        if ^([string]::IsNullOrWhiteSpace^($path^)^) {&rem cj >
echo(            continue&rem ck >
echo(        }&rem cl >
echo(        if ^(-not ^(Test-Path -LiteralPath $path^)^) {&rem cm >
echo(            $missing++&rem cn >
echo(            Write-RescueLog -Level 'INFO' -Message ^(^"Profile folder is missing and was not deleted: {0} SID {1}^" -f $path, $userProfile.SID^)&rem co >
echo(        }&rem cp >
echo(    }&rem cq >
echo(    if ^($missing -eq 0^) {&rem cr >
echo(        Write-RescueLog -Level 'OK' -Message 'Every registered profile folder is present.'&rem cs >
echo(    }&rem ct >
echo(}&rem cu >
echo(catch {&rem cv >
echo(    $failed = $true&rem cw >
echo(    Write-RescueLog -Level 'ERROR' -Message ^(^"Could not read user profiles: {0}^" -f $_.Exception.Message^)&rem cx >
echo(}&rem cy >
echo(&rem cz >
echo(Write-RescueLog -Level 'INFO' -Message ^(^"Log: {0}^" -f $script:RescueLog^)&rem da >
echo(if ^($failed^) {&rem db >
echo(    exit 1&rem dc >
echo(}&rem dd >
echo(exit 0&rem de >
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

