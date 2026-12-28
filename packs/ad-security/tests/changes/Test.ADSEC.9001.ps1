function Test-MtAdsecPrivilegedGroupChange {
    <#
    .SYNOPSIS
    Lists members added to or removed from privileged groups within the change window.
    #>
    [MaesterTest(
        Id           = 'ADSEC.9001',
        Title        = 'Privileged group membership changes should be expected',
        Product      = 'ad',
        Feature      = 'groups',
        Area         = 'privileged-access',
        ResourceType = 'Group',
        Severity     = 'Info',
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
            $change = $null; $when = $null
            if ($value.Removed) {
                if ($value.Removed -ge $window.Since) {
                    $change = switch (Get-AdsecMembershipEnd -Removed $value.Removed -Member $member) {
                        'Deleted' { 'Removed when the account was deleted' }
                        'Unknown' { 'Removed, or account deleted' }
                        default { 'Removed' }
                    }
                    $when = $value.Removed
                }
            } elseif ($member.IsDeleted) {
                # With the Recycle Bin, a deleted account's membership is kept, inactive, so it can be restored.
                if ($value.Created -and $value.Created -ge $window.Since) { $change = 'Added, account since deleted'; $when = $value.Created }
                elseif ($member.DeletedAt -and $member.DeletedAt -ge $window.Since) { $change = 'Account deleted while a member'; $when = $member.DeletedAt }
                elseif (-not $member.Readable -and $value.Changed -and $value.Changed -ge $window.Since) { $change = 'Changed, account since deleted'; $when = $value.Changed; $unknownDeleted++ }
            } elseif ($value.Changed -and $value.Changed -ge $window.Since) {
                $change = 'Added'; $when = $value.Changed
            }
            if (-not $change) { continue }
            [pscustomobject]@{
                _Ids             = @($group.DistinguishedName, $group.Name) + @($member.Ids)
                Group            = $group.Name
                Member           = $member.Label
                Change           = $change
                When             = Format-AdsecDate -Date $when
                'Originating DC' = $value.OriginatingDc
            }
        }
    }
    if ($unread -eq $groups.Count) { return (Complete-AdsecInvestigate -Reason 'The membership history of the privileged groups could not be read.') }
    $note = @(
        if ($unread -gt 0) { "The membership history of $unread privileged group(s) could not be read." }
        if ($unknownDeleted -gt 0) { "$unknownDeleted change(s) concern deleted accounts that could not be read from Deleted Objects (that needs administrator rights), so when they were added or deleted is not exact." }
    ) -join ' '
    return (Complete-AdsecCheck -TestId 'ADSEC.9001' -Rows $rows -Note $note `
        -PassSummary "Well done. No privileged group membership changed in the last $($window.Days) days." `
        -FailSummary "{0} privileged group membership change(s) in the last $($window.Days) days. Confirm each was expected.")
}
