function Test-MtEntraConnectSyncAccount {
    <#
    .SYNOPSIS
    Microsoft Entra Connect Sync should sign in with an application, not a user account.

    .DESCRIPTION
    Finds enabled user accounts in the two directory synchronization roles. The last successful
    sign-in helps identify possible migration leftovers. Only a server-side check can confirm
    the credential in use on each server.

    .EXAMPLE
    Invoke-MtTest -Id MT.1325

    .LINK
    https://maester.dev/docs/tests/MT.1325
    #>
    [MaesterTest(
        Id                 = 'MT.1325',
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

    try {
        $members = @(Get-MtRoleMember -Role DirectorySynchronizationAccounts, OnPremisesDirectorySyncAccount -ErrorAction Stop |
                Where-Object { $_.'@odata.type' -notin '#microsoft.graph.servicePrincipal', '#microsoft.graph.group' } | Sort-Object -Property id -Unique)
        $select = 'id', 'userPrincipalName', 'accountEnabled'
        $users = foreach ($member in $members) {
            try {
                Invoke-MtGraphRequest -RelativeUri 'users' -UniqueId $member.id -Select ($select + 'signInActivity') -ErrorAction Stop
            } catch {
                # signInActivity needs Microsoft Entra ID P1 and permission to read sign-ins. The account can be read without it.
                Invoke-MtGraphRequest -RelativeUri 'users' -UniqueId $member.id -Select $select -ErrorAction Stop
            }
        }
        $isSynced = $members.Count -gt 0 -or (Invoke-MtGraphRequest -RelativeUri 'organization' -ErrorAction Stop).onPremisesSyncEnabled
    } catch {
        if ($_.Exception.Response.StatusCode -notin 401, 403) { throw }
        Add-MtTestResultDetail -SkippedBecause NotAuthorized
        return $null
    }
    if (-not $isSynced) {
        Add-MtTestResultDetail -SkippedBecause NotApplicable -Result 'Directory synchronization is not configured and neither role has a user account.'
        return $null
    }

    $failed = $false
    $details = foreach ($user in $users) {
        $upn = $user.userPrincipalName
        $name = Get-MtSafeMarkdown $upn
        if ($upn -like 'ADToAADSyncServiceAccount@*') {
            "$name is the Cloud Sync account. This check covers Connect Sync."
            continue
        }
        if ($user.accountEnabled -eq $false) {
            "$name is disabled. Check each server before you delete it."
            continue
        }

        $failed = $true
        # The name is only a hint: cloned servers can share an account.
        $hint = if ($upn -match '^Sync_([a-z0-9-]+)_[a-z0-9]{12}@') { " Its name points to **$($Matches[1])**." }
        # The other two sign-in dates also count failed attempts.
        $last = $user.signInActivity.lastSuccessfulSignInDateTime -as [datetimeoffset]
        if ($null -eq $last) {
            "Maester couldn't see when $name last signed in. Check whether a sync server still uses it.$hint"
        } elseif ($last -gt [datetimeoffset]::UtcNow.AddDays(-7)) {
            "$name last signed in successfully on $($last.UtcDateTime.ToString('yyyy-MM-dd')) (UTC). A sync server may still use it.$hint"
        } else {
            "$name last signed in successfully on $($last.UtcDateTime.ToString('yyyy-MM-dd')) (UTC). It may be left over from a migration. Check each server before you delete it.$hint"
        }
    }

    $list = if ($details) { "`n`n- " + ($details -join "`n- ") }
    if ($failed) {
        Add-MtTestResultDetail -Result ("An enabled user account can still run directory synchronization. Microsoft requires application-based authentication instead, and synchronization can stop on servers that don't use it after the deadline in this guide." + $list)
        return $false
    }
    Add-MtTestResultDetail -Result ("Well done. Neither directory synchronization role has an enabled Connect Sync user account." + $list)
    return $true
}
