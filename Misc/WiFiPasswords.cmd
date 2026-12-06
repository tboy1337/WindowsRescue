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
    set "WR_PS1=%TEMP%\windowsrescue_wifi_%RANDOM%_%RANDOM%.ps1"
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
echo(# Show saved Wi-Fi keys on the console. Keys are not written to a file.
echo($ErrorActionPreference = 'Stop'
echo(
echo(function Get-WifiKeyFromProfileXml {
echo(    param([AllowNull(^)][AllowEmptyString(^)][string]$Xml^)
echo(    if ([string]::IsNullOrWhiteSpace($Xml^)^) { return $null }
echo(    $document = New-Object System.Xml.XmlDocument
echo(    $document.LoadXml($Xml^)
echo(    $nodes = $document.GetElementsByTagName('keyMaterial'^)
echo(    if ($nodes.Count -eq 0^) { return $null }
echo(    $value = [string]$nodes[0].InnerText
echo(    if ([string]::IsNullOrEmpty($value^)^) { return $null }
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
echo(        [DllImport(^"wlanapi.dll^"^)]
echo(        public static extern uint WlanOpenHandle(uint dwClientVersion, IntPtr pReserved, out uint pdwNegotiatedVersion, out IntPtr phClientHandle^);
echo(
echo(        [DllImport(^"wlanapi.dll^"^)]
echo(        public static extern uint WlanCloseHandle(IntPtr hClientHandle, IntPtr pReserved^);
echo(
echo(        [DllImport(^"wlanapi.dll^"^)]
echo(        public static extern uint WlanEnumInterfaces(IntPtr hClientHandle, IntPtr pReserved, out IntPtr ppInterfaceList^);
echo(
echo(        [DllImport(^"wlanapi.dll^"^)]
echo(        public static extern uint WlanGetProfileList(IntPtr hClientHandle, ref Guid pInterfaceGuid, IntPtr pReserved, out IntPtr ppProfileList^);
echo(
echo(        [DllImport(^"wlanapi.dll^", CharSet = CharSet.Unicode^)]
echo(        public static extern uint WlanGetProfile(IntPtr hClientHandle, ref Guid pInterfaceGuid, string strProfileName, IntPtr pReserved, out IntPtr pstrProfileXml, ref uint pdwFlags, out uint pdwGrantedAccess^);
echo(
echo(        [DllImport(^"wlanapi.dll^"^)]
echo(        public static extern void WlanFreeMemory(IntPtr pMemory^);
echo(    }
echo(
echo(    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode^)]
echo(    public struct InterfaceInfo {
echo(        public Guid InterfaceGuid;
echo(        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256^)]
echo(        public string Description;
echo(        public uint State;
echo(    }
echo(
echo(    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode^)]
echo(    public struct ProfileInfo {
echo(        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256^)]
echo(        public string ProfileName;
echo(        public uint Flags;
echo(    }
echo(}
echo('@
echo(    Add-Type -TypeDefinition $definition -ErrorAction Stop
echo(    $client = [IntPtr]::Zero
echo(    $version = 0
echo(    $open = [WindowsRescue.Wlan.Native]::WlanOpenHandle(2, [IntPtr]::Zero, [ref]$version, [ref]$client^)
echo(    if ($open -ne 0^) { throw ^"WlanOpenHandle failed with code $open.^" }
echo(    $profiles = New-Object System.Collections.Generic.List[object]
echo(    try {
echo(        $interfaceList = [IntPtr]::Zero
echo(        $enum = [WindowsRescue.Wlan.Native]::WlanEnumInterfaces($client, [IntPtr]::Zero, [ref]$interfaceList^)
echo(        if ($enum -ne 0^) { throw ^"WlanEnumInterfaces failed with code $enum.^" }
echo(        try {
echo(            $count = [Runtime.InteropServices.Marshal]::ReadInt32($interfaceList^)
echo(            $interfaceSize = [Runtime.InteropServices.Marshal]::SizeOf([type][WindowsRescue.Wlan.InterfaceInfo]^)
echo(            $cursor = [IntPtr]($interfaceList.ToInt64(^) + 8^)
echo(            for ($i = 0; $i -lt $count; $i++^) {
echo(                $info = [Runtime.InteropServices.Marshal]::PtrToStructure($cursor, [type][WindowsRescue.Wlan.InterfaceInfo]^)
echo(                $cursor = [IntPtr]($cursor.ToInt64(^) + $interfaceSize^)
echo(                $guid = $info.InterfaceGuid
echo(                $profileList = [IntPtr]::Zero
echo(                $listCode = [WindowsRescue.Wlan.Native]::WlanGetProfileList($client, [ref]$guid, [IntPtr]::Zero, [ref]$profileList^)
echo(                if ($listCode -ne 0^) { continue }
echo(                try {
echo(                    $profileCount = [Runtime.InteropServices.Marshal]::ReadInt32($profileList^)
echo(                    $profileSize = [Runtime.InteropServices.Marshal]::SizeOf([type][WindowsRescue.Wlan.ProfileInfo]^)
echo(                    $profileCursor = [IntPtr]($profileList.ToInt64(^) + 8^)
echo(                    for ($p = 0; $p -lt $profileCount; $p++^) {
echo(                        $wlanProfile = [Runtime.InteropServices.Marshal]::PtrToStructure($profileCursor, [type][WindowsRescue.Wlan.ProfileInfo]^)
echo(                        $profileCursor = [IntPtr]($profileCursor.ToInt64(^) + $profileSize^)
echo(                        $xmlPtr = [IntPtr]::Zero
echo(                        $flags = [uint32][WindowsRescue.Wlan.Native]::GetPlaintextKey
echo(                        $access = [uint32]0
echo(                        $profileGuid = $info.InterfaceGuid
echo(                        $code = [WindowsRescue.Wlan.Native]::WlanGetProfile($client, [ref]$profileGuid, $wlanProfile.ProfileName, [IntPtr]::Zero, [ref]$xmlPtr, [ref]$flags, [ref]$access^)
echo(                        $xml = $null
echo(                        if ($code -eq 0 -and $xmlPtr -ne [IntPtr]::Zero^) {
echo(                            $xml = [Runtime.InteropServices.Marshal]::PtrToStringUni($xmlPtr^)
echo(                            [WindowsRescue.Wlan.Native]::WlanFreeMemory($xmlPtr^)
echo(                        }
echo(                        $profiles.Add([pscustomobject]@{ Name = $wlanProfile.ProfileName; Xml = $xml; ReadFailed = ($code -ne 0^) }^)
echo(                    }
echo(                }
echo(                finally {
echo(                    if ($profileList -ne [IntPtr]::Zero^) { [WindowsRescue.Wlan.Native]::WlanFreeMemory($profileList^) }
echo(                }
echo(            }
echo(        }
echo(        finally {
echo(            if ($interfaceList -ne [IntPtr]::Zero^) { [WindowsRescue.Wlan.Native]::WlanFreeMemory($interfaceList^) }
echo(        }
echo(    }
echo(    finally {
echo(        if ($client -ne [IntPtr]::Zero^) { [void][WindowsRescue.Wlan.Native]::WlanCloseHandle($client, [IntPtr]::Zero^) }
echo(    }
echo(    return @($profiles^)
echo(}
echo(
echo(if ($MyInvocation.InvocationName -ne '.'^) {
echo(    try {
echo(        $profiles = @(Get-WifiProfile^)
echo(    }
echo(    catch {
echo(        Write-Host (^"Could not read Wi-Fi profiles: {0}^" -f $_.Exception.Message^)
echo(        exit 1
echo(    }
echo(    if ($profiles.Count -eq 0^) {
echo(        Write-Host 'No saved Wi-Fi profiles were found.'
echo(        exit 0
echo(    }
echo(    foreach ($savedProfile in $profiles^) {
echo(        Write-Host '----------------------------------------'
echo(        Write-Host (^"Network: {0}^" -f $savedProfile.Name^)
echo(        if ($savedProfile.ReadFailed -or [string]::IsNullOrEmpty($savedProfile.Xml^)^) {
echo(            Write-Host 'Password: (could not read this profile^)'
echo(            continue
echo(        }
echo(        $key = Get-WifiKeyFromProfileXml -Xml $savedProfile.Xml
echo(        if ($null -eq $key^) {
echo(            Write-Host 'Password: (open network, no key^)'
echo(        }
echo(        else {
echo(            Write-Host (^"Password: {0}^" -f $key^)
echo(        }
echo(    }
echo(    exit 0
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

