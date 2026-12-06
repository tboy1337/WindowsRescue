# Show saved Wi-Fi keys on the console. Keys are not written to a file.
$ErrorActionPreference = 'Stop'

function Get-WifiKeyFromProfileXml {
    param([AllowNull()][AllowEmptyString()][string]$Xml)
    if ([string]::IsNullOrWhiteSpace($Xml)) { return $null }
    $document = New-Object System.Xml.XmlDocument
    $document.LoadXml($Xml)
    $nodes = $document.GetElementsByTagName('keyMaterial')
    if ($nodes.Count -eq 0) { return $null }
    $value = [string]$nodes[0].InnerText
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
    Add-Type -TypeDefinition $definition -ErrorAction Stop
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
                if ($listCode -ne 0) { continue }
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
    return @($profiles)
}

if ($MyInvocation.InvocationName -ne '.') {
    try {
        $profiles = @(Get-WifiProfile)
    }
    catch {
        Write-Host ("Could not read Wi-Fi profiles: {0}" -f $_.Exception.Message)
        exit 1
    }
    if ($profiles.Count -eq 0) {
        Write-Host 'No saved Wi-Fi profiles were found.'
        exit 0
    }
    foreach ($savedProfile in $profiles) {
        Write-Host '----------------------------------------'
        Write-Host ("Network: {0}" -f $savedProfile.Name)
        if ($savedProfile.ReadFailed -or [string]::IsNullOrEmpty($savedProfile.Xml)) {
            Write-Host 'Password: (could not read this profile)'
            continue
        }
        $key = Get-WifiKeyFromProfileXml -Xml $savedProfile.Xml
        if ($null -eq $key) {
            Write-Host 'Password: (open network, no key)'
        }
        else {
            Write-Host ("Password: {0}" -f $key)
        }
    }
    exit 0
}
