function Test-MtAdsecPrivilegedShadowCredential {
    <#
    .SYNOPSIS
    Lists enabled Tier 0 user accounts with values in msDS-KeyCredentialLink.
    #>
    [MaesterTest(
        Id           = 'ADSEC.4008',
        Title        = 'Privileged user accounts should not have unexpected key credentials',
        Product      = 'ad',
        Feature      = 'permissions',
        Area         = 'privileged-access',
        ResourceType = 'User',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1556'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:user:ReadProperty'),
        Tag          = ('ADSEC', 'Permissions')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $rows = foreach ($account in Get-AdsecTier0Account -Attributes 'msDS-KeyCredentialLink') {
        if ((Get-AdsecObjectClass -Entry $account) -notin 'user', 'inetOrgPerson' -or (Test-AdsecUacFlag -Entry $account -Flag 0x2)) { continue }
        $keys = $account.'msDS-KeyCredentialLink'
        if ($null -eq $keys) { continue }
        $count = if ($keys -is [byte[]] -or $keys -is [string]) { 1 } else { @($keys).Count }
        New-AdsecAccountRow -Entry $account -NoDistinguishedName -Column ([ordered]@{ 'Tier 0 through' = $account.Via; 'Key credentials' = $count })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.4008' -Rows $rows `
        -PassSummary 'Well done. No enabled Tier 0 user account has a key credential.' `
        -FailSummary '{0} enabled Tier 0 user account(s) have key credentials, each of which can be used to sign in as the account without its password.')
}
