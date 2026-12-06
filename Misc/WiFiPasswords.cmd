@echo off
rem Purpose: Display selected wireless profile information.
setlocal EnableExtensions DisableDelayedExpansion
set "ERRORLEVEL="
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" || exit /b 1
if defined WINDOWSRESCUE_EXTRACT goto :extract
set "WR_DIR=%TEMP%\windowsrescue_WiFiPasswords_%RANDOM%_%RANDOM%"
md "%WR_DIR%" || exit /b 1
set "WR_PS1=%WR_DIR%\run.ps1"
call :write_ps1
if errorlevel 1 goto :write_failed
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -File "%WR_PS1%"
set "RC=%ERRORLEVEL%"
goto :cleanup

:write_failed
set "RC=1"

:cleanup
if exist "%WR_PS1%" del /q "%WR_PS1%"
rd "%WR_DIR%" || exit /b 1
exit /b %RC%

:extract
rem The extraction gate requires this caller-supplied path.
rem LINT:IGNORE E006
set "WR_PS1=%WINDOWSRESCUE_EXTRACT%"

rem Write the embedded PowerShell script to WR_PS1 and return its write status.
:write_ps1
(
echo(# Show saved Wi-Fi keys on the console. Keys are not written to a file.
echo($ErrorActionPreference = 'Stop'
echo(
echo(function Get-WifiKeyFromProfileXml {
echo(    param^([AllowNull^(^)][AllowEmptyString^(^)][string]$Xml^)
echo(    if ^([string]::IsNullOrWhiteSpace^($Xml^)^) { return $null }
echo(    $document = New-Object System.Xml.XmlDocument
echo(    $document.XmlResolver = $null
echo(    if ^($Xml -match '^<!DOCTYPE'^) { throw 'Unexpected profile document type.' }
echo(    try { $document.LoadXml^($Xml^) } catch { throw 'Invalid profile XML.' }
echo(    $sharedKey = $document.SelectSingleNode^(^"/*[local-name^(^)='WLANProfile']/*[local-name^(^)='MSM']/*[local-name^(^)='security']/*[local-name^(^)='sharedKey']^"^)
echo(    if ^(-not $sharedKey^) { return $null }
echo(    $protected = $sharedKey.SelectSingleNode^(^"*[local-name^(^)='protected']^"^)
echo(    if ^($protected -and $protected.InnerText -notin @^('false', '0'^)^) { throw 'Protected key is unavailable.' }
echo(    $node = $sharedKey.SelectSingleNode^(^"*[local-name^(^)='keyMaterial']^"^)
echo(    if ^(-not $node^) { return $null }
echo(    $value = [string]$node.InnerText
echo(    if ^([string]::IsNullOrEmpty^($value^)^) { return $null }
echo(    return $value
echo(}
echo(
echo(function Get-WifiProfile {
echo(    $definition = @'
echo(using System;
echo(using System.Runtime.InteropServices;
echo(
echo(namespace WindowsRescue.Wlan {
echo(    public static class Native {
echo(        public const uint GetPlaintextKey = 4;
echo(
echo(        [DllImport^(^"wlanapi.dll^"^)]
echo(        public static extern uint WlanOpenHandle^(uint dwClientVersion, IntPtr pReserved, out uint pdwNegotiatedVersion, out IntPtr phClientHandle^);
echo(
rem LINT:IGNORE P002
echo(        [DllImport^(^"wlanapi.dll^"^)]
echo(        public static extern uint WlanCloseHandle^(IntPtr hClientHandle, IntPtr pReserved^);
echo(
rem LINT:IGNORE P002
echo(        [DllImport^(^"wlanapi.dll^"^)]
echo(        public static extern uint WlanEnumInterfaces^(IntPtr hClientHandle, IntPtr pReserved, out IntPtr ppInterfaceList^);
echo(
rem LINT:IGNORE P002
echo(        [DllImport^(^"wlanapi.dll^"^)]
echo(        public static extern uint WlanGetProfileList^(IntPtr hClientHandle, ref Guid pInterfaceGuid, IntPtr pReserved, out IntPtr ppProfileList^);
echo(
echo(        [DllImport^(^"wlanapi.dll^", CharSet = CharSet.Unicode^)]
echo(        public static extern uint WlanGetProfile^(IntPtr hClientHandle, ref Guid pInterfaceGuid, string strProfileName, IntPtr pReserved, out IntPtr pstrProfileXml, ref uint pdwFlags, out uint pdwGrantedAccess^);
echo(
rem LINT:IGNORE P002
echo(        [DllImport^(^"wlanapi.dll^"^)]
echo(        public static extern void WlanFreeMemory^(IntPtr pMemory^);
echo(    }
echo(
echo(    [StructLayout^(LayoutKind.Sequential, CharSet = CharSet.Unicode^)]
echo(    public struct InterfaceInfo {
echo(        public Guid InterfaceGuid;
echo(        [MarshalAs^(UnmanagedType.ByValTStr, SizeConst = 256^)]
echo(        public string Description;
echo(        public uint State;
echo(    }
echo(
echo(    [StructLayout^(LayoutKind.Sequential, CharSet = CharSet.Unicode^)]
echo(    public struct ProfileInfo {
echo(        [MarshalAs^(UnmanagedType.ByValTStr, SizeConst = 256^)]
echo(        public string ProfileName;
echo(        public uint Flags;
echo(    }
echo(}
echo('@
echo(    if ^(-not ^('WindowsRescue.Wlan.Native' -as [type]^)^) {
echo(        Add-Type -TypeDefinition $definition -ErrorAction Stop
echo(    }
echo(    $client = [IntPtr]::Zero
echo(    $version = 0
echo(    $open = [WindowsRescue.Wlan.Native]::WlanOpenHandle^(2, [IntPtr]::Zero, [ref]$version, [ref]$client^)
echo(    if ^($open -ne 0^) { throw ^"WlanOpenHandle failed with code $open.^" }
echo(    $profiles = New-Object System.Collections.Generic.List[object]
echo(    try {
echo(        $interfaceList = [IntPtr]::Zero
echo(        $enum = [WindowsRescue.Wlan.Native]::WlanEnumInterfaces^($client, [IntPtr]::Zero, [ref]$interfaceList^)
echo(        if ^($enum -ne 0^) { throw ^"WlanEnumInterfaces failed with code $enum.^" }
echo(        try {
echo(            $count = [Runtime.InteropServices.Marshal]::ReadInt32^($interfaceList^)
echo(            $interfaceSize = [Runtime.InteropServices.Marshal]::SizeOf^([type][WindowsRescue.Wlan.InterfaceInfo]^)
echo(            $cursor = [IntPtr]^($interfaceList.ToInt64^(^) + 8^)
echo(            for ^($i = 0; $i -lt $count; $i++^) {
echo(                $info = [Runtime.InteropServices.Marshal]::PtrToStructure^($cursor, [type][WindowsRescue.Wlan.InterfaceInfo]^)
echo(                $cursor = [IntPtr]^($cursor.ToInt64^(^) + $interfaceSize^)
echo(                $guid = $info.InterfaceGuid
echo(                $profileList = [IntPtr]::Zero
echo(                $listCode = [WindowsRescue.Wlan.Native]::WlanGetProfileList^($client, [ref]$guid, [IntPtr]::Zero, [ref]$profileList^)
echo(                if ^($listCode -ne 0^) { throw ^"Wi-Fi profile listing failed with code $listCode.^" }
echo(                try {
echo(                    $profileCount = [Runtime.InteropServices.Marshal]::ReadInt32^($profileList^)
echo(                    $profileSize = [Runtime.InteropServices.Marshal]::SizeOf^([type][WindowsRescue.Wlan.ProfileInfo]^)
echo(                    $profileCursor = [IntPtr]^($profileList.ToInt64^(^) + 8^)
echo(                    for ^($p = 0; $p -lt $profileCount; $p++^) {
echo(                        $wlanProfile = [Runtime.InteropServices.Marshal]::PtrToStructure^($profileCursor, [type][WindowsRescue.Wlan.ProfileInfo]^)
echo(                        $profileCursor = [IntPtr]^($profileCursor.ToInt64^(^) + $profileSize^)
echo(                        $xmlPtr = [IntPtr]::Zero
echo(                        $flags = [uint32][WindowsRescue.Wlan.Native]::GetPlaintextKey
echo(                        $access = [uint32]0
echo(                        $profileGuid = $info.InterfaceGuid
echo(                        $code = [WindowsRescue.Wlan.Native]::WlanGetProfile^($client, [ref]$profileGuid, $wlanProfile.ProfileName, [IntPtr]::Zero, [ref]$xmlPtr, [ref]$flags, [ref]$access^)
echo(                        $xml = $null
echo(                        if ^($code -eq 0 -and $xmlPtr -ne [IntPtr]::Zero^) {
echo(                            $xml = [Runtime.InteropServices.Marshal]::PtrToStringUni^($xmlPtr^)
echo(                            [WindowsRescue.Wlan.Native]::WlanFreeMemory^($xmlPtr^)
echo(                        }
echo(                        $profiles.Add^([pscustomobject]@{ Name = $wlanProfile.ProfileName; Xml = $xml; ReadFailed = ^($code -ne 0^) }^)
echo(                    }
echo(                }
echo(                finally {
echo(                    if ^($profileList -ne [IntPtr]::Zero^) { [WindowsRescue.Wlan.Native]::WlanFreeMemory^($profileList^) }
echo(                }
echo(            }
echo(        }
echo(        finally {
echo(            if ^($interfaceList -ne [IntPtr]::Zero^) { [WindowsRescue.Wlan.Native]::WlanFreeMemory^($interfaceList^) }
echo(        }
echo(    }
echo(    finally {
echo(        if ^($client -ne [IntPtr]::Zero^) { [void][WindowsRescue.Wlan.Native]::WlanCloseHandle^($client, [IntPtr]::Zero^) }
echo(    }
echo(    return $profiles.ToArray^(^)
echo(}
echo(
echo(function Test-WifiDisplayConsent {
echo(    if ^([Console]::IsOutputRedirected -or [Console]::IsInputRedirected -or $Host.Name -ne 'ConsoleHost'^) {
echo(        return $false
echo(    }
echo(    [Console]::Write^('Display saved Wi-Fi keys on this console? [y/N] '^)
echo(    return ^([Console]::ReadLine^(^) -eq 'y'^)
echo(}
echo(
echo(function Wait-WifiDisplayAcknowledgement {
echo(    [Console]::Write^('Press Enter to close the display.'^)
echo(    [void][Console]::ReadLine^(^)
echo(}
echo(
echo(function Show-WifiProfile {
echo(    if ^(-not ^(Test-WifiDisplayConsent^)^) {
echo(        Write-Host 'No keys requested. An interactive console and explicit confirmation are required.'
echo(        return 1
echo(    }
echo(    try {
echo(        $profiles = @^(Get-WifiProfile^)
echo(    }
echo(    catch {
echo(        Write-Host ^(^"Could not read Wi-Fi profiles: {0}^" -f $_.Exception.Message^)
echo(        return 1
echo(    }
echo(    if ^($profiles.Count -eq 0^) {
echo(        Write-Host 'No saved Wi-Fi profiles were found.'
echo(        return 0
echo(    }
echo(    $status = 0
echo(    $displayedKey = $false
echo(    foreach ^($savedProfile in $profiles^) {
echo(        Write-Host '----------------------------------------'
echo(        [Console]::WriteLine^(^('Network: {0}' -f ^($savedProfile.Name -replace '[\p{Cc}]', '?'^)^)^)
echo(        if ^($savedProfile.ReadFailed -or [string]::IsNullOrEmpty^($savedProfile.Xml^)^) {
echo(            Write-Host 'Password: ^(could not read this profile^)'
echo(            $status = 1
echo(            continue
echo(        }
echo(        try { $key = Get-WifiKeyFromProfileXml -Xml $savedProfile.Xml }
echo(        catch {
echo(            Write-Host 'Password: ^(unavailable^)'
echo(            $status = 1
echo(            continue
echo(        }
echo(        if ^($null -eq $key^) {
echo(            Write-Host 'Password: ^(no shared key in this profile^)'
echo(        }
echo(        else {
echo(            [Console]::WriteLine^(^('Password: {0}' -f ^($key -replace '[\p{Cc}]', '?'^)^)^)
echo(            $displayedKey = $true
echo(        }
echo(    }
echo(    if ^($displayedKey^) { Wait-WifiDisplayAcknowledgement }
echo(    return $status
echo(}
echo(
echo(if ^($MyInvocation.InvocationName -ne '.'^) {
echo(    exit ^(Show-WifiProfile^)
echo(}
) > "%WR_PS1%" || exit /b 1
exit /b 0
