# Report local account and profile problems. The only change this script makes
# is starting the User Profile service when it is stopped.
$ErrorActionPreference = 'Stop'

function Start-RescueLog {
    $dir = Join-Path $env:SystemRoot 'Logs\WindowsRescue\UserAccounts'
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    $acl = New-Object System.Security.AccessControl.DirectorySecurity
    $acl.SetAccessRuleProtection($true, $false)
    $inherit = [System.Security.AccessControl.InheritanceFlags]'ContainerInherit,ObjectInherit'
    $none = [System.Security.AccessControl.PropagationFlags]::None
    $allow = [System.Security.AccessControl.AccessControlType]::Allow
    $rights = [System.Security.AccessControl.FileSystemRights]::FullControl
    foreach ($sid in @('S-1-5-18', 'S-1-5-32-544')) {
        $id = New-Object System.Security.Principal.SecurityIdentifier $sid
        $rule = New-Object System.Security.AccessControl.FileSystemAccessRule($id, $rights, $inherit, $none, $allow)
        $acl.AddAccessRule($rule)
    }
    Set-Acl -LiteralPath $dir -AclObject $acl -ErrorAction Stop
    $script:RescueLog = Join-Path $dir ('user_accounts_{0}.log' -f (Get-Date -Format 'yyyyMMdd_HHmmss'))
}

function Write-RescueLog {
    param(
        [Parameter(Mandatory)][string]$Level,
        [Parameter(Mandatory)][string]$Message
    )
    $line = '{0} [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message
    Write-Host $line
    if ($script:RescueLog) {
        Add-Content -LiteralPath $script:RescueLog -Value $line -Encoding UTF8
    }
}

function Invoke-AccountRepair {
    Start-RescueLog
    $failed = $false
    Write-RescueLog -Level 'INFO' -Message 'User account check started. Disabled accounts are listed and left disabled. Profiles are not deleted.'

    try {
        $profileService = Get-Service -Name 'ProfSvc' -ErrorAction Stop
        if ($profileService.Status -eq 'Running') {
            Write-RescueLog -Level 'OK' -Message 'User Profile service is running.'
        }
        elseif ($profileService.Status -eq 'Stopped' -and $profileService.StartType -ne 'Disabled') {
            Write-RescueLog -Level 'INFO' -Message 'User Profile service is stopped. Starting it.'
            Start-Service -Name 'ProfSvc' -ErrorAction Stop
            if ((Get-Service -Name 'ProfSvc').Status -ne 'Running') {
                throw 'User Profile service did not reach Running.'
            }
            Write-RescueLog -Level 'OK' -Message 'User Profile service started.'
        }
        else {
            Write-RescueLog -Level 'WARN' -Message ("User Profile service state {0}, startup {1}; left unchanged." -f $profileService.Status, $profileService.StartType)
        }
    }
    catch {
        $failed = $true
        Write-RescueLog -Level 'ERROR' -Message ("User Profile service check failed: {0}" -f $_.Exception.Message)
    }

    try {
        $users = @(Get-LocalUser -ErrorAction Stop)
        $disabled = @($users | Where-Object { -not $_.Enabled })
        if ($disabled.Count -eq 0) {
            Write-RescueLog -Level 'OK' -Message 'No disabled local accounts.'
        }
        else {
            foreach ($account in $disabled) {
                Write-RescueLog -Level 'INFO' -Message ("Disabled account left unchanged: {0} ({1})" -f $account.Name, $account.SID.Value)
            }
        }
    }
    catch {
        $failed = $true
        Write-RescueLog -Level 'ERROR' -Message ("Could not list local accounts: {0}" -f $_.Exception.Message)
    }

    try {
        $profiles = @(Get-CimInstance -ClassName Win32_UserProfile -ErrorAction Stop)
        $missing = 0
        foreach ($userProfile in $profiles) {
            $path = [string]$userProfile.LocalPath
            if ([string]::IsNullOrWhiteSpace($path)) {
                $missing++
                Write-RescueLog -Level 'WARN' -Message ("Registered profile has no folder path: SID {0}." -f $userProfile.SID)
                continue
            }
            if (-not (Test-Path -LiteralPath $path -PathType Container)) {
                $missing++
                Write-RescueLog -Level 'INFO' -Message ("Profile folder is missing and was not deleted: {0} SID {1}" -f $path, $userProfile.SID)
            }
        }
        if ($missing -eq 0) {
            Write-RescueLog -Level 'OK' -Message 'Every registered profile folder is present.'
        }
    }
    catch {
        $failed = $true
        Write-RescueLog -Level 'ERROR' -Message ("Could not read user profiles: {0}" -f $_.Exception.Message)
    }

    Write-RescueLog -Level 'INFO' -Message ("Log: {0}" -f $script:RescueLog)
    if ($failed) {
        return 1
    }
    return 0
}

if ($MyInvocation.InvocationName -ne '.') { exit (Invoke-AccountRepair) }
