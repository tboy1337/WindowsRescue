@echo off
rem Purpose: print saved Wi-Fi keys on the console.

setlocal EnableExtensions DisableDelayedExpansion
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" >nul 2>&1
if errorlevel 1 (
    echo ERROR: Could not change to %SystemRoot%\System32.
    exit /b 1
)


if not defined WINDOWSRESCUE_EXTRACT set "WINDOWSRESCUE_EXTRACT="
    set "WR_RAND=%RANDOM%"
    set "WR_PS1=%TEMP%\windowsrescue_wifi_%WR_RAND%_%RANDOM%.ps1"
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
echo(# Show saved Wi-Fi keys on the console. Keys are not written to a file.&rem a >
echo($ErrorActionPreference = 'Stop'&rem b >
echo(&rem c >
echo(function Get-WifiKeyFromProfileXml {&rem d >
echo(    param^([AllowNull^(^)][AllowEmptyString^(^)][string]$Xml^)&rem e >
echo(    if ^([string]::IsNullOrWhiteSpace^($Xml^)^) { return $null }&rem f >
echo(    $document = New-Object System.Xml.XmlDocument&rem g >
echo(    $document.LoadXml^($Xml^)&rem h >
echo(    $nodes = $document.GetElementsByTagName^('keyMaterial'^)&rem i >
echo(    if ^($nodes.Count -eq 0^) { return $null }&rem j >
echo(    $value = [string]$nodes[0].InnerText&rem k >
echo(    if ^([string]::IsNullOrEmpty^($value^)^) { return $null }&rem l >
echo(    return $value&rem m >
echo(}&rem n >
echo(&rem o >
echo(function Get-WifiProfile {&rem p >
echo(    $definition = @'&rem q >
echo(using System;&rem r >
echo(using System.Runtime.InteropServices;&rem s >
echo(&rem t >
echo(namespace WindowsRescue.Wlan {&rem u >
echo(    public static class Native {&rem v >
echo(        public const uint GetPlaintextKey = 4;&rem w >
echo(&rem x >
echo(        [DllImport^(^"wlanapi.dll^"^)]&rem y >
echo(        public static extern uint WlanOpenHandle^(uint dwClientVersion, IntPtr pReserved, out uint pdwNegotiatedVersion, out IntPtr phClientHandle^);&rem z >
echo(&rem aa >
echo(        [DllImport^(^"wlanapi.dll^"^)]&rem ab >
echo(        public static extern uint WlanCloseHandle^(IntPtr hClientHandle, IntPtr pReserved^);&rem ac >
echo(&rem ad >
echo(        [DllImport^(^"wlanapi.dll^"^)]&rem ae >
echo(        public static extern uint WlanEnumInterfaces^(IntPtr hClientHandle, IntPtr pReserved, out IntPtr ppInterfaceList^);&rem af >
echo(&rem ag >
echo(        [DllImport^(^"wlanapi.dll^"^)]&rem ah >
echo(        public static extern uint WlanGetProfileList^(IntPtr hClientHandle, ref Guid pInterfaceGuid, IntPtr pReserved, out IntPtr ppProfileList^);&rem ai >
echo(&rem aj >
echo(        [DllImport^(^"wlanapi.dll^", CharSet = CharSet.Unicode^)]&rem ak >
echo(        public static extern uint WlanGetProfile^(IntPtr hClientHandle, ref Guid pInterfaceGuid, string strProfileName, IntPtr pReserved, out IntPtr pstrProfileXml, ref uint pdwFlags, out uint pdwGrantedAccess^);&rem al >
echo(&rem am >
echo(        [DllImport^(^"wlanapi.dll^"^)]&rem an >
echo(        public static extern void WlanFreeMemory^(IntPtr pMemory^);&rem ao >
echo(    }&rem ap >
echo(&rem aq >
echo(    [StructLayout^(LayoutKind.Sequential, CharSet = CharSet.Unicode^)]&rem ar >
echo(    public struct InterfaceInfo {&rem as >
echo(        public Guid InterfaceGuid;&rem at >
echo(        [MarshalAs^(UnmanagedType.ByValTStr, SizeConst = 256^)]&rem au >
echo(        public string Description;&rem av >
echo(        public uint State;&rem aw >
echo(    }&rem ax >
echo(&rem ay >
echo(    [StructLayout^(LayoutKind.Sequential, CharSet = CharSet.Unicode^)]&rem az >
echo(    public struct ProfileInfo {&rem ba >
echo(        [MarshalAs^(UnmanagedType.ByValTStr, SizeConst = 256^)]&rem bb >
echo(        public string ProfileName;&rem bc >
echo(        public uint Flags;&rem bd >
echo(    }&rem be >
echo(}&rem bf >
echo('@&rem bg >
echo(    Add-Type -TypeDefinition $definition -ErrorAction Stop&rem bh >
echo(    $client = [IntPtr]::Zero&rem bi >
echo(    $version = 0&rem bj >
echo(    $open = [WindowsRescue.Wlan.Native]::WlanOpenHandle^(2, [IntPtr]::Zero, [ref]$version, [ref]$client^)&rem bk >
echo(    if ^($open -ne 0^) { throw ^"WlanOpenHandle failed with code $open.^" }&rem bl >
echo(    $profiles = New-Object System.Collections.Generic.List[object]&rem bm >
echo(    try {&rem bn >
echo(        $interfaceList = [IntPtr]::Zero&rem bo >
echo(        $enum = [WindowsRescue.Wlan.Native]::WlanEnumInterfaces^($client, [IntPtr]::Zero, [ref]$interfaceList^)&rem bp >
echo(        if ^($enum -ne 0^) { throw ^"WlanEnumInterfaces failed with code $enum.^" }&rem bq >
echo(        try {&rem br >
echo(            $count = [Runtime.InteropServices.Marshal]::ReadInt32^($interfaceList^)&rem bs >
echo(            $interfaceSize = [Runtime.InteropServices.Marshal]::SizeOf^([type][WindowsRescue.Wlan.InterfaceInfo]^)&rem bt >
echo(            $cursor = [IntPtr]^($interfaceList.ToInt64^(^) + 8^)&rem bu >
echo(            for ^($i = 0; $i -lt $count; $i++^) {&rem bv >
echo(                $info = [Runtime.InteropServices.Marshal]::PtrToStructure^($cursor, [type][WindowsRescue.Wlan.InterfaceInfo]^)&rem bw >
echo(                $cursor = [IntPtr]^($cursor.ToInt64^(^) + $interfaceSize^)&rem bx >
echo(                $guid = $info.InterfaceGuid&rem by >
echo(                $profileList = [IntPtr]::Zero&rem bz >
echo(                $listCode = [WindowsRescue.Wlan.Native]::WlanGetProfileList^($client, [ref]$guid, [IntPtr]::Zero, [ref]$profileList^)&rem ca >
echo(                if ^($listCode -ne 0^) { continue }&rem cb >
echo(                try {&rem cc >
echo(                    $profileCount = [Runtime.InteropServices.Marshal]::ReadInt32^($profileList^)&rem cd >
echo(                    $profileSize = [Runtime.InteropServices.Marshal]::SizeOf^([type][WindowsRescue.Wlan.ProfileInfo]^)&rem ce >
echo(                    $profileCursor = [IntPtr]^($profileList.ToInt64^(^) + 8^)&rem cf >
echo(                    for ^($p = 0; $p -lt $profileCount; $p++^) {&rem cg >
echo(                        $wlanProfile = [Runtime.InteropServices.Marshal]::PtrToStructure^($profileCursor, [type][WindowsRescue.Wlan.ProfileInfo]^)&rem ch >
echo(                        $profileCursor = [IntPtr]^($profileCursor.ToInt64^(^) + $profileSize^)&rem ci >
echo(                        $xmlPtr = [IntPtr]::Zero&rem cj >
echo(                        $flags = [uint32][WindowsRescue.Wlan.Native]::GetPlaintextKey&rem ck >
echo(                        $access = [uint32]0&rem cl >
echo(                        $profileGuid = $info.InterfaceGuid&rem cm >
echo(                        $code = [WindowsRescue.Wlan.Native]::WlanGetProfile^($client, [ref]$profileGuid, $wlanProfile.ProfileName, [IntPtr]::Zero, [ref]$xmlPtr, [ref]$flags, [ref]$access^)&rem cn >
echo(                        $xml = $null&rem co >
echo(                        if ^($code -eq 0 -and $xmlPtr -ne [IntPtr]::Zero^) {&rem cp >
echo(                            $xml = [Runtime.InteropServices.Marshal]::PtrToStringUni^($xmlPtr^)&rem cq >
echo(                            [WindowsRescue.Wlan.Native]::WlanFreeMemory^($xmlPtr^)&rem cr >
echo(                        }&rem cs >
echo(                        $profiles.Add^([pscustomobject]@{ Name = $wlanProfile.ProfileName; Xml = $xml; ReadFailed = ^($code -ne 0^) }^)&rem ct >
echo(                    }&rem cu >
echo(                }&rem cv >
echo(                finally {&rem cw >
echo(                    if ^($profileList -ne [IntPtr]::Zero^) { [WindowsRescue.Wlan.Native]::WlanFreeMemory^($profileList^) }&rem cx >
echo(                }&rem cy >
echo(            }&rem cz >
echo(        }&rem da >
echo(        finally {&rem db >
echo(            if ^($interfaceList -ne [IntPtr]::Zero^) { [WindowsRescue.Wlan.Native]::WlanFreeMemory^($interfaceList^) }&rem dc >
echo(        }&rem dd >
echo(    }&rem de >
echo(    finally {&rem df >
echo(        if ^($client -ne [IntPtr]::Zero^) { [void][WindowsRescue.Wlan.Native]::WlanCloseHandle^($client, [IntPtr]::Zero^) }&rem dg >
echo(    }&rem dh >
echo(    return @^($profiles^)&rem di >
echo(}&rem dj >
echo(&rem dk >
echo(if ^($MyInvocation.InvocationName -ne '.'^) {&rem dl >
echo(    try {&rem dm >
echo(        $profiles = @^(Get-WifiProfile^)&rem dn >
echo(    }&rem do >
echo(    catch {&rem dp >
echo(        Write-Host ^(^"Could not read Wi-Fi profiles: {0}^" -f $_.Exception.Message^)&rem dq >
echo(        exit 1&rem dr >
echo(    }&rem ds >
echo(    if ^($profiles.Count -eq 0^) {&rem dt >
echo(        Write-Host 'No saved Wi-Fi profiles were found.'&rem du >
echo(        exit 0&rem dv >
echo(    }&rem dw >
echo(    foreach ^($savedProfile in $profiles^) {&rem dx >
echo(        Write-Host '----------------------------------------'&rem dy >
echo(        Write-Host ^(^"Network: {0}^" -f $savedProfile.Name^)&rem dz >
echo(        if ^($savedProfile.ReadFailed -or [string]::IsNullOrEmpty^($savedProfile.Xml^)^) {&rem ea >
echo(            Write-Host 'Pass^
word: ^(could not read this profile^)'&rem eb >
echo(            continue&rem ec >
echo(        }&rem ed >
echo(        $key = Get-WifiKeyFromProfileXml -Xml $savedProfile.Xml&rem ee >
echo(        if ^($null -eq $key^) {&rem ef >
echo(            Write-Host 'Pass^
word: ^(open network, no key^)'&rem eg >
echo(        }&rem eh >
echo(        else {&rem ei >
echo(            Write-Host ^(^"Pass^
word: {0}^" -f $key^)&rem ej >
echo(        }&rem ek >
echo(    }&rem el >
echo(    exit 0&rem em >
echo(}&rem en >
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

