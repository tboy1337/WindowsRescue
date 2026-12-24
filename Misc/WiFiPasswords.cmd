@echo off
rem Purpose: Display selected wireless profile information.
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
# Show saved Wi-Fi keys on the console. Keys are not written to a file.
$ErrorActionPreference = 'Stop'

function Get-WifiKeyFromProfileXml {
    param([AllowNull()][AllowEmptyString()][string]$Xml)
    if ([string]::IsNullOrWhiteSpace($Xml)) { return $null }
    $document = New-Object System.Xml.XmlDocument
    $document.XmlResolver = $null
    if ($Xml -match '<!DOCTYPE') { throw 'Unexpected profile document type.' }
    try { $document.LoadXml($Xml) } catch { throw 'Invalid profile XML.' }
    $sharedKey = $document.SelectSingleNode("/*[local-name()='WLANProfile']/*[local-name()='MSM']/*[local-name()='security']/*[local-name()='sharedKey']")
    if (-not $sharedKey) { return $null }
    $protected = $sharedKey.SelectSingleNode("*[local-name()='protected']")
    if ($protected -and $protected.InnerText -notin @('false', '0')) { throw 'Protected key is unavailable.' }
    $node = $sharedKey.SelectSingleNode("*[local-name()='keyMaterial']")
    if (-not $node) { return $null }
    $value = [string]$node.InnerText
    if ([string]::IsNullOrEmpty($value)) { return $null }
    return $value
}

function Get-WifiProfile {
    $definition = @'
using System;
using System.Runtime.InteropServices;

namespace WindowsRescue.Wlan {
    public static class Native {
        public const uint GetPlaintextKey = 4;

        [DllImport("wlanapi.dll")]
        public static extern uint WlanOpenHandle(uint dwClientVersion, IntPtr pReserved, out uint pdwNegotiatedVersion, out IntPtr phClientHandle);

        [DllImport("wlanapi.dll")]
        public static extern uint WlanCloseHandle(IntPtr hClientHandle, IntPtr pReserved);

        [DllImport("wlanapi.dll")]
        public static extern uint WlanEnumInterfaces(IntPtr hClientHandle, IntPtr pReserved, out IntPtr ppInterfaceList);

        [DllImport("wlanapi.dll")]
        public static extern uint WlanGetProfileList(IntPtr hClientHandle, ref Guid pInterfaceGuid, IntPtr pReserved, out IntPtr ppProfileList);

        [DllImport("wlanapi.dll", CharSet = CharSet.Unicode)]
        public static extern uint WlanGetProfile(IntPtr hClientHandle, ref Guid pInterfaceGuid, string strProfileName, IntPtr pReserved, out IntPtr pstrProfileXml, ref uint pdwFlags, out uint pdwGrantedAccess);

        [DllImport("wlanapi.dll")]
        public static extern void WlanFreeMemory(IntPtr pMemory);
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct InterfaceInfo {
        public Guid InterfaceGuid;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)]
        public string Description;
        public uint State;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct ProfileInfo {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)]
        public string ProfileName;
        public uint Flags;
    }
}
'@
    if (-not ('WindowsRescue.Wlan.Native' -as [type])) {
        Add-Type -TypeDefinition $definition -ErrorAction Stop
    }
    $client = [IntPtr]::Zero
    $version = 0
    $open = [WindowsRescue.Wlan.Native]::WlanOpenHandle(2, [IntPtr]::Zero, [ref]$version, [ref]$client)
    if ($open -ne 0) { throw "WlanOpenHandle failed with code $open." }
    $profiles = New-Object System.Collections.Generic.List[object]
    try {
        $interfaceList = [IntPtr]::Zero
        $enum = [WindowsRescue.Wlan.Native]::WlanEnumInterfaces($client, [IntPtr]::Zero, [ref]$interfaceList)
        if ($enum -ne 0) { throw "WlanEnumInterfaces failed with code $enum." }
        try {
            $count = [Runtime.InteropServices.Marshal]::ReadInt32($interfaceList)
            $interfaceSize = [Runtime.InteropServices.Marshal]::SizeOf([type][WindowsRescue.Wlan.InterfaceInfo])
            $cursor = [IntPtr]($interfaceList.ToInt64() + 8)
            for ($i = 0; $i -lt $count; $i++) {
                $info = [Runtime.InteropServices.Marshal]::PtrToStructure($cursor, [type][WindowsRescue.Wlan.InterfaceInfo])
                $cursor = [IntPtr]($cursor.ToInt64() + $interfaceSize)
                $guid = $info.InterfaceGuid
                $profileList = [IntPtr]::Zero
                $listCode = [WindowsRescue.Wlan.Native]::WlanGetProfileList($client, [ref]$guid, [IntPtr]::Zero, [ref]$profileList)
                if ($listCode -ne 0) { throw "Wi-Fi profile listing failed with code $listCode." }
                try {
                    $profileCount = [Runtime.InteropServices.Marshal]::ReadInt32($profileList)
                    $profileSize = [Runtime.InteropServices.Marshal]::SizeOf([type][WindowsRescue.Wlan.ProfileInfo])
                    $profileCursor = [IntPtr]($profileList.ToInt64() + 8)
                    for ($p = 0; $p -lt $profileCount; $p++) {
                        $wlanProfile = [Runtime.InteropServices.Marshal]::PtrToStructure($profileCursor, [type][WindowsRescue.Wlan.ProfileInfo])
                        $profileCursor = [IntPtr]($profileCursor.ToInt64() + $profileSize)
                        $xmlPtr = [IntPtr]::Zero
                        $flags = [uint32][WindowsRescue.Wlan.Native]::GetPlaintextKey
                        $access = [uint32]0
                        $profileGuid = $info.InterfaceGuid
                        $code = [WindowsRescue.Wlan.Native]::WlanGetProfile($client, [ref]$profileGuid, $wlanProfile.ProfileName, [IntPtr]::Zero, [ref]$xmlPtr, [ref]$flags, [ref]$access)
                        $xml = $null
                        if ($code -eq 0 -and $xmlPtr -ne [IntPtr]::Zero) {
                            $xml = [Runtime.InteropServices.Marshal]::PtrToStringUni($xmlPtr)
                            [WindowsRescue.Wlan.Native]::WlanFreeMemory($xmlPtr)
                        }
                        $profiles.Add([pscustomobject]@{ Name = $wlanProfile.ProfileName; Xml = $xml; ReadFailed = ($code -ne 0) })
                    }
                }
                finally {
                    if ($profileList -ne [IntPtr]::Zero) { [WindowsRescue.Wlan.Native]::WlanFreeMemory($profileList) }
                }
            }
        }
        finally {
            if ($interfaceList -ne [IntPtr]::Zero) { [WindowsRescue.Wlan.Native]::WlanFreeMemory($interfaceList) }
        }
    }
    finally {
        if ($client -ne [IntPtr]::Zero) { [void][WindowsRescue.Wlan.Native]::WlanCloseHandle($client, [IntPtr]::Zero) }
    }
    return $profiles.ToArray()
}

function Test-WifiDisplayConsent {
    if ([Console]::IsOutputRedirected -or [Console]::IsInputRedirected -or $Host.Name -ne 'ConsoleHost') {
        return $false
    }
    [Console]::Write('Display saved Wi-Fi keys on this console? [y/N] ')
    return ([Console]::ReadLine() -eq 'y')
}

function Wait-WifiDisplayAcknowledgement {
    [Console]::Write('Press Enter to close the display.')
    [void][Console]::ReadLine()
}

function Show-WifiProfile {
    if (-not (Test-WifiDisplayConsent)) {
        Write-Host 'No keys requested. An interactive console and explicit confirmation are required.'
        return 1
    }
    try {
        $profiles = @(Get-WifiProfile)
    }
    catch {
        Write-Host ("Could not read Wi-Fi profiles: {0}" -f $_.Exception.Message)
        return 1
    }
    if ($profiles.Count -eq 0) {
        Write-Host 'No saved Wi-Fi profiles were found.'
        return 0
    }
    $status = 0
    $displayedKey = $false
    foreach ($savedProfile in $profiles) {
        Write-Host '----------------------------------------'
        [Console]::WriteLine(('Network: {0}' -f ($savedProfile.Name -replace '[\p{Cc}]', '?')))
        if ($savedProfile.ReadFailed -or [string]::IsNullOrEmpty($savedProfile.Xml)) {
            Write-Host 'Password: (could not read this profile)'
            $status = 1
            continue
        }
        try { $key = Get-WifiKeyFromProfileXml -Xml $savedProfile.Xml }
        catch {
            Write-Host 'Password: (unavailable)'
            $status = 1
            continue
        }
        if ($null -eq $key) {
            Write-Host 'Password: (no shared key in this profile)'
        }
        else {
            [Console]::WriteLine(('Password: {0}' -f ($key -replace '[\p{Cc}]', '?')))
            $displayedKey = $true
        }
    }
    if ($displayedKey) { Wait-WifiDisplayAcknowledgement }
    return $status
}

if ($MyInvocation.InvocationName -ne '.') {
    exit (Show-WifiProfile)
}
