function Test-MtAdsecSidHistoryChange {
    <#
    .SYNOPSIS
    Lists accounts whose sIDHistory changed within the change window.
    #>
    [MaesterTest(
        Id           = 'ADSEC.9007',
        Title        = 'SID history should not have changed recently',
        Product      = 'ad',
        Feature      = 'account-security',
        Area         = 'privileged-access',
        ResourceType = 'User',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1134.005'),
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

    $window = Get-AdsecChangeWindow
    $filter = "(&(sIDHistory=*)(whenChanged>=$(ConvertTo-AdsecGeneralizedTimeFilter -Date $window.Since)))"
    try {
        $entries = @(Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $filter -Attributes 'sAMAccountName', 'sIDHistory', 'objectSid', 'objectClass', 'userAccountControl')
    } catch {
        return (Complete-AdsecInvestigate -Reason 'Accounts with SID history could not be searched for.')
    }
    $unread = 0
    $rows = foreach ($entry in $entries) {
        $metadata = Get-AdsecAttributeMetadata -DistinguishedName $entry.DistinguishedName
        if ($null -eq $metadata) { $unread++; continue }
        $change = $metadata['sidhistory']
        if ($null -eq $change -or -not $change.Changed -or $change.Changed -lt $window.Since) { continue }
        New-AdsecAccountRow -Entry $entry -NoDistinguishedName -Column ([ordered]@{
                'SIDs in history' = @(ConvertTo-AdsecByteArrayList -Value $entry.sIDHistory).Count
                Changed           = Format-AdsecDate -Date $change.Changed
                'Originating DC'  = $change.OriginatingDc
            })
    }
    $note = if ($unread -gt 0) { "The replication metadata of $unread account(s) could not be read." }
    return (Complete-AdsecCheck -TestId 'ADSEC.9007' -Rows $rows -Note $note `
        -PassSummary "Well done. No account's SID history changed in the last $($window.Days) days." `
        -FailSummary "{0} account(s) had their SID history changed in the last $($window.Days) days. Confirm each was part of a migration.")
}
