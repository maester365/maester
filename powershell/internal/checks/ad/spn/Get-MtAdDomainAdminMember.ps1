function Get-MtAdDomainAdminMember {
    <#
    .SYNOPSIS
    Resolves the members of Domain Admins for the AD-SPN-12 and AD-SPN-13 checks.

    .DESCRIPTION
    Identifies Domain Admins by the domain SID and RID 512, walks its direct and nested
    members, and adds the users whose primary group is Domain Admins or a group nested in
    it, which the member attribute doesn't list. RID 500 alone identifies the built-in
    Administrator account, not the group.

    User members are returned in Users. Computers, managed service accounts and foreign
    security principals are returned in NotEvaluated, because the checks read the SPNs of
    user accounts only. Members that are none of these are returned in Unresolved, so a
    caller never reads an incomplete membership as a clean one. Problem is set when the
    Domain Admins group itself can't be identified.

    The Domain, Groups and Users categories come from Get-MtADDomainState, which returns the
    state the calling check already collected in this session.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $DomainState = Get-MtADDomainState -Categories @('Domain', 'Groups', 'Users')
    if ($null -eq $DomainState -or $null -eq $DomainState.Domain -or $null -eq $DomainState.Groups -or $null -eq $DomainState.Users) {
        throw 'Domain, group or user data could not be collected; cannot resolve Domain Admins.'
    }

    # SIDs come back as SecurityIdentifier objects or as strings.
    function ConvertTo-MtAdSidText {
        param([object] $Sid)

        if ($null -eq $Sid) { return '' }
        if ($Sid.PSObject.Properties['Value'] -and $null -ne $Sid.Value) { return [string]$Sid.Value }
        return [string]$Sid
    }

    $nonUserKinds = @{
        'computer'                            = 'Computer'
        'msDS-GroupManagedServiceAccount'     = 'Group managed service account'
        'msDS-ManagedServiceAccount'          = 'Managed service account'
        'msDS-DelegatedManagedServiceAccount' = 'Delegated managed service account'
        'foreignSecurityPrincipal'            = 'Foreign security principal'
    }

    $membership = [pscustomobject]@{
        Problem      = $null
        Users        = @()
        NotEvaluated = @()
        Unresolved   = @()
    }

    $domainSid = ConvertTo-MtAdSidText -Sid $DomainState.Domain.DomainSID
    if ([string]::IsNullOrWhiteSpace($domainSid)) {
        $membership.Problem = 'The domain SID is unavailable, so the Domain Admins group (RID 512) could not be identified.'
        return $membership
    }
    $adminGroup = @($DomainState.Groups | Where-Object { (ConvertTo-MtAdSidText -Sid $_.Sid) -eq "$domainSid-512" })
    if ($adminGroup.Count -ne 1) {
        $membership.Problem = 'The Domain Admins group (RID 512) could not be identified in the group inventory.'
        return $membership
    }

    $usersByDn = @{}
    $adminUserDns = @{}
    $usersByPrimaryGroupId = @{}
    foreach ($user in @($DomainState.Users)) {
        $userDn = [string]$user.DistinguishedName
        if ([string]::IsNullOrWhiteSpace($userDn)) { continue }
        $usersByDn[$userDn] = $user
        # Primary group membership isn't recorded in the group's member attribute.
        if ($user.PrimaryGroupId -eq 512) { $adminUserDns[$userDn] = $true }
        if ($null -ne $user.PrimaryGroupId) {
            $primaryGroupId = [string]$user.PrimaryGroupId
            if (-not $usersByPrimaryGroupId.ContainsKey($primaryGroupId)) { $usersByPrimaryGroupId[$primaryGroupId] = [System.Collections.Generic.List[string]]::new() }
            $usersByPrimaryGroupId[$primaryGroupId].Add($userDn)
        }
    }
    $groupDns = @{}
    $groupRids = @{}
    foreach ($group in @($DomainState.Groups)) {
        $groupDn = [string]$group.DistinguishedName
        $groupDns[$groupDn] = $true
        # A primary group ID is the RID of a group in the user's own domain.
        $groupSid = ConvertTo-MtAdSidText -Sid $group.Sid
        if ($groupSid.StartsWith("$domainSid-", [System.StringComparison]::OrdinalIgnoreCase)) {
            $groupRids[$groupDn] = $groupSid.Substring($domainSid.Length + 1)
        }
    }

    $notEvaluated = [System.Collections.Generic.List[object]]::new()
    $unresolved = [System.Collections.Generic.List[object]]::new()
    $seenOthers = @{}
    $pending = [System.Collections.Generic.Queue[object]]::new()
    $visitedGroups = @{ ([string]$adminGroup[0].DistinguishedName) = $true }
    $connection = New-MtAdProtocolConnection -ProtocolEvidence $DomainState.ProtocolEvidence
    try {
        foreach ($member in @(Get-MtLdapGroupMember -Connection $connection -GroupDistinguishedName $adminGroup[0].DistinguishedName)) {
            $pending.Enqueue($member)
        }
        while ($pending.Count -gt 0) {
            $member = $pending.Dequeue()
            $memberDn = [string]$member.DistinguishedName
            $objectClass = [string]$member.ObjectClass
            $memberName = if ([string]::IsNullOrWhiteSpace([string]$member.Name)) { $memberDn } else { [string]$member.Name }

            if ($usersByDn.ContainsKey($memberDn)) {
                $adminUserDns[$memberDn] = $true
            } elseif ($groupDns.ContainsKey($memberDn) -or $objectClass -eq 'group') {
                if (-not $visitedGroups.ContainsKey($memberDn)) {
                    $visitedGroups[$memberDn] = $true
                    # Users whose primary group is this nested group aren't in its member attribute either.
                    if ($groupRids.ContainsKey($memberDn) -and $usersByPrimaryGroupId.ContainsKey($groupRids[$memberDn])) {
                        foreach ($primaryMemberDn in $usersByPrimaryGroupId[$groupRids[$memberDn]]) { $adminUserDns[$primaryMemberDn] = $true }
                    }
                    foreach ($child in @(Get-MtLdapGroupMember -Connection $connection -GroupDistinguishedName $memberDn)) {
                        $pending.Enqueue($child)
                    }
                }
            } elseif ($seenOthers.ContainsKey($memberDn)) {
                continue
            } elseif ($nonUserKinds.ContainsKey($objectClass) -or [bool]$member.IsForeignSecurityPrincipal) {
                $seenOthers[$memberDn] = $true
                $kind = if ($nonUserKinds.ContainsKey($objectClass)) { $nonUserKinds[$objectClass] } else { $nonUserKinds['foreignSecurityPrincipal'] }
                $notEvaluated.Add([pscustomobject]@{ Name = $memberName; DistinguishedName = $memberDn; Kind = $kind })
            } else {
                $seenOthers[$memberDn] = $true
                $unresolved.Add([pscustomobject]@{ Name = $memberName; DistinguishedName = $memberDn })
            }
        }
    } finally {
        $connection.Dispose()
    }

    $membership.Users = @($DomainState.Users | Where-Object { $adminUserDns.ContainsKey([string]$_.DistinguishedName) })
    $membership.NotEvaluated = @($notEvaluated)
    $membership.Unresolved = @($unresolved)
    return $membership
}
