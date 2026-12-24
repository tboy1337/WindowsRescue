# Repair Network Store Interface permissions so a TCP/IP reset can finish.
$ErrorActionPreference = 'Stop'

function Repair-NsiResetAcl {
    [CmdletBinding()]
    param()

    if ($ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage') {
        throw ('PowerShell is running in {0} mode; this repair needs FullLanguage.' -f $ExecutionContext.SessionState.LanguageMode)
    }

    $keys = @(
        'SYSTEM\CurrentControlSet\Control\Nsi\{eb004a00-9b1a-11d4-9123-0050047759bc}\4',
        'SYSTEM\CurrentControlSet\Control\Nsi\{eb004a00-9b1a-11d4-9123-0050047759bc}\26',
        'SYSTEM\CurrentControlSet\Control\Nsi\{eb004a01-9b1a-11d4-9123-0050047759bc}\4',
        'SYSTEM\CurrentControlSet\Control\Nsi\{eb004a01-9b1a-11d4-9123-0050047759bc}\25',
        'SYSTEM\CurrentControlSet\Control\Nsi\{eb004a01-9b1a-11d4-9123-0050047759bc}\26',
        'SYSTEM\CurrentControlSet\Control\Nsi\{eb004a1c-9b1a-11d4-9123-0050047759bc}\0'
    )
    foreach ($sub in $keys) {
        $rk = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($sub, $true)
        if ($null -eq $rk) {
            Write-Host ('NSI key missing: {0}' -f $sub)
            continue
        }
        try {
            Write-Host ('Granting Administrators and SYSTEM FullControl on {0}' -f $sub)
            $acl = $rk.GetAccessControl()
            foreach ($identity in @('BUILTIN\Administrators', 'NT AUTHORITY\SYSTEM')) {
                $rule = New-Object System.Security.AccessControl.RegistryAccessRule(
                    $identity,
                    [System.Security.AccessControl.RegistryRights]::FullControl,
                    [System.Security.AccessControl.InheritanceFlags]::ContainerInherit,
                    [System.Security.AccessControl.PropagationFlags]::None,
                    [System.Security.AccessControl.AccessControlType]::Allow)
                $acl.SetAccessRule($rule)
            }
            $rk.SetAccessControl($acl)
        }
        finally {
            $rk.Close()
        }
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    Repair-NsiResetAcl
    exit 0
}
