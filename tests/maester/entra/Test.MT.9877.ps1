function Test-MtEntraConnectSyncAccount {
    <#
    .SYNOPSIS
    Microsoft Entra Connect Sync should sign in with an application, not a user account.

    .DESCRIPTION
    Finds enabled user accounts in the two directory synchronization roles. The last successful
    sign-in helps identify possible migration leftovers. Only a server-side check can confirm
    the credential in use on each server.

    .EXAMPLE
    Invoke-MtTest -Id MT.9877

    .LINK
    https://maester.dev/docs/tests/MT.9877
    #>
    [MaesterTest(
        Id                 = 'MT.9877',
        Title              = 'Microsoft Entra Connect Sync should sign in with an application, not a user account.',
        Product            = 'entra',
        Feature            = 'hybrid-identity',
        Area               = 'infrastructure',
        ResourceType       = 'User',
        Severity           = 'High',
        UserImpact         = 'Low',
        ImplementationCost = 'Medium',
        Mitre              = 'T1078.004',
        Service            = 'Graph',
        Author             = 'julien-ly'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $userIds = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $details = [System.Collections.Generic.List[string]]::new()
    $readError = $null
    $denied = $false
    $failed = $false

    # A missing permission on one role must not hide an enabled account in the other.
    foreach ($role in 'DirectorySynchronizationAccounts', 'OnPremisesDirectorySyncAccount') {
        try {
            $members = @(Get-MtRoleMember -Role $role -ErrorAction Stop)
        } catch {
            if ($_.Exception.Response.StatusCode -in 401, 403) { $denied = $true }
            else { $readError = $_ }
            $details.Add("Maester couldn't read the $role role.")
            continue
        }
        foreach ($member in $members) {
            if ($member.'@odata.type' -in '#microsoft.graph.servicePrincipal', '#microsoft.graph.group') { continue }
            if ($member.'@odata.type' -ne '#microsoft.graph.user' -or -not ($member.id -as [guid])) {
                $readError = "Graph returned an incomplete member of the $role role."
                $details.Add($readError)
                continue
            }
            $null = $userIds.Add($member.id)
        }
    }

    $properties = 'id', 'userPrincipalName', 'accountEnabled'
    $withActivity = $properties + 'signInActivity'
    $users = @{}
    if ($userIds.Count -gt 1) {
        try {
            foreach ($user in Invoke-MtGraphRequest -RelativeUri 'users' -UniqueId @($userIds) -Select $withActivity -ErrorAction Stop) {
                $users[$user.id] = $user
            }
        } catch {
            # Recover individual errors below. Graph successes in a partial batch are already cached.
            Write-Verbose 'Reading sync accounts individually after an incomplete batch.'
        }
    }

    $cutoff = [datetime]::UtcNow.AddDays(-7)
    foreach ($id in $userIds) {
        $user = $users[$id]
        if ($null -eq $user) {
            try {
                try {
                    $user = Invoke-MtGraphRequest -RelativeUri 'users' -UniqueId $id -Select $withActivity -ErrorAction Stop
                } catch {
                    # Reading activity requires a premium license and additional access. The basic lookup still works without it.
                    if ($_.Exception.Response.StatusCode -ne 403 -and
                        $_.ErrorDetails.Message -notmatch 'AadPremiumLicenseRequired|Authentication_RequestFromNonPremiumTenantOrB2CTenant') { throw }
                    $user = Invoke-MtGraphRequest -RelativeUri 'users' -UniqueId $id -Select $properties -ErrorAction Stop
                }
            } catch {
                if ($_.Exception.Response.StatusCode -in 401, 403) { $denied = $true }
                else { $readError = $_ }
                $details.Add("Maester couldn't read a synchronization account.")
                continue
            }
        }

        $upn = $user.userPrincipalName
        if ($user.id -ne $id -or $upn -notmatch '^[^@\s]+@[^@\s]+$' -or $user.accountEnabled -isnot [bool]) {
            $readError = 'Graph returned incomplete synchronization account data.'
            $details.Add($readError)
            continue
        }
        $name = Get-MtSafeMarkdown $upn
        if ($upn -match '^ADToAADSyncServiceAccount@') {
            $details.Add("$name is the Cloud Sync account. This check covers Connect Sync.")
            continue
        }
        if (-not $user.accountEnabled) {
            $details.Add("$name is disabled. Check each server before removing the account.")
            continue
        }

        $failed = $true
        $hint = if ($upn -match '^Sync_([a-z0-9-]+)_[a-z0-9]{12}@') {
            " Its name points to **$(Get-MtSafeMarkdown $Matches[1])**."
        }
        # The other two activity timestamps include unsuccessful attempts.
        $last = $user.signInActivity.lastSuccessfulSignInDateTime
        $success = if ($last) { $last -as [datetimeoffset] }
        if ($null -eq $success) {
            $details.Add("Maester couldn't see when $name last signed in. Check whether a sync server still uses it.$hint")
        } else {
            $utc = $success.UtcDateTime
            $message = "$name last signed in successfully on $($utc.ToString('yyyy-MM-dd')) (UTC)."
            if ($utc -gt $cutoff) {
                $details.Add("$message A sync server may still use it.$hint")
            } else {
                $details.Add("$message It may be left over from a migration. Check each server before you delete it.$hint")
            }
        }
    }

    $list = if ($details.Count) { "`n`n- " + ($details -join "`n- ") }
    if ($failed) {
        Add-MtTestResultDetail -Result ("An enabled user account still has a directory synchronization role. [Check each server](https://maester.dev/docs/tests/MT.9877) before switching credentials or removing an account." + $list)
        return $false
    }
    if ($readError) { throw $readError }
    if ($denied) {
        Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result ($details -join ' ')
        return $null
    }
    if ($userIds.Count -eq 0) {
        try {
            $organization = Invoke-MtGraphRequest -RelativeUri 'organization' -ErrorAction Stop
        } catch {
            if ($_.Exception.Response.StatusCode -notin 401, 403) { throw }
            Add-MtTestResultDetail -SkippedBecause NotAuthorized
            return $null
        }
        if ($organization.onPremisesSyncEnabled -ne $true) {
            Add-MtTestResultDetail -SkippedBecause NotApplicable -Result 'Directory synchronization is not configured and neither role has a user account.'
            return $null
        }
    }
    Add-MtTestResultDetail -Result ("Well done. Neither directory synchronization role has an enabled Connect Sync user account." + $list)
    return $true
}
