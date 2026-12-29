function Test-MtAdsecEphemeralPrivilegedMember {
    <#
    .SYNOPSIS
    Lists members added to a privileged group and removed again within 48 hours, during the change window.
    #>
    [MaesterTest(
        Id           = 'ADSEC.9002',
        Title        = 'Accounts should not be made privileged for only a short time',
        Product      = 'ad',
        Feature      = 'groups',
        Area         = 'privileged-access',
        ResourceType = 'Group',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1098'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:user:ReadProperty'),
        Tag          = ('ADSEC', 'ChangeDetection')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $privileged = Get-AdsecPrivilegedPrincipal
    if ($null -eq $privileged) { return (Complete-AdsecInvestigate -Reason 'The privileged groups could not be read, so Tier 0 principals cannot be told apart from others.') }
    $window = Get-AdsecChangeWindow
    $groups = @($privileged.Groups | Where-Object { $_.DistinguishedName -and $_.Sid -notmatch '-50[02]$' })
    if ($groups.Count -eq 0) { return (Complete-AdsecInvestigate -Reason 'No privileged group could be found.') }
    $unread = 0
    $unknownDeleted = 0
    $rows = foreach ($group in $groups) {
        $metadata = Get-AdsecValueMetadata -DistinguishedName $group.DistinguishedName
        if ($null -eq $metadata) { $unread++; continue }
        foreach ($value in $metadata.Values) {
            $member = Get-AdsecMemberInfo -DistinguishedName $value.ValueDn
            # A membership ends when the member is removed or, with the Recycle Bin, when the account is deleted.
            $end = $null; $how = $null
            if ($value.Removed) {
                $end = $value.Removed
                $how = switch (Get-AdsecMembershipEnd -Removed $value.Removed -Member $member) {
                    'Deleted' { 'Account deleted' }
                    'Unknown' { 'Removed, or account deleted' }
                    default { 'Removed from group' }
                }
            }
            elseif ($member.IsDeleted) {
                if ($member.DeletedAt) { $end = $member.DeletedAt; $how = 'Account deleted' }
                elseif ($value.Created -and $value.Created -ge $window.Since) { $unknownDeleted++ }
            }
            if (-not $end -or -not $value.Created -or $end -lt $window.Since) { continue }
            $hours = ($end - $value.Created).TotalHours
            if ($hours -lt 0 -or $hours -gt 48) { continue }
            [pscustomobject]@{
                _Ids         = @($group.DistinguishedName, $group.Name) + @($member.Ids)
                Group        = $group.Name
                Member       = $member.Label
                Added        = Format-AdsecDate -Date $value.Created
                Ended        = Format-AdsecDate -Date $end
                'Ended by'   = $how
                'Member for' = Format-AdsecDuration -Hours $hours
            }
        }
    }
    if ($unread -eq $groups.Count) { return (Complete-AdsecInvestigate -Reason 'The membership history of the privileged groups could not be read.') }
    $note = @(
        if ($unread -gt 0) { "The membership history of $unread privileged group(s) could not be read." }
        if ($unknownDeleted -gt 0) { "$unknownDeleted member(s) added in the window have since been deleted, but could not be read from Deleted Objects (that needs administrator rights), so how long they were members is unknown." }
    ) -join ' '
    return (Complete-AdsecCheck -TestId 'ADSEC.9002' -Rows $rows -Note $note `
        -PassSummary "Well done. No account was a member of a privileged group for less than 48 hours in the last $($window.Days) days." `
        -FailSummary "{0} account(s) were members of a privileged group for less than 48 hours in the last $($window.Days) days.")
}
