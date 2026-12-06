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
