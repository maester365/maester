function Test-MtAdsecTier0RoamingProfile {
    <#
    .SYNOPSIS
    Lists enabled Tier 0 user accounts with a roaming profile path.
    #>
    [MaesterTest(
        Id           = 'ADSEC.3018',
        Title        = 'Privileged accounts should not use roaming profiles',
        Product      = 'ad',
        Feature      = 'account-security',
        Area         = 'privileged-access',
        ResourceType = 'User',
        Severity     = 'Low',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1547'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:user:ReadProperty'),
        Tag          = ('ADSEC', 'Privileged')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $rows = foreach ($account in Get-AdsecTier0Account -Attributes 'profilePath') {
        if ((Get-AdsecObjectClass -Entry $account) -notin 'user', 'inetOrgPerson' -or (Test-AdsecUacFlag -Entry $account -Flag 0x2) -or -not $account.profilePath) { continue }
        New-AdsecAccountRow -Entry $account -NoDistinguishedName -Column ([ordered]@{ 'Tier 0 through' = $account.Via; 'Profile path' = $account.profilePath })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.3018' -Rows $rows `
        -PassSummary 'Well done. No enabled Tier 0 user account has a roaming profile.' `
        -FailSummary '{0} enabled Tier 0 user account(s) have a roaming profile stored on a file share.')
}
