function Test-MtAdsecPrivilegedPasswordNeverExpires {
    <#
    .SYNOPSIS
    Lists enabled Tier 0 user accounts whose password never expires.
    #>
    [MaesterTest(
        Id           = 'ADSEC.3001',
        Title        = 'Privileged account passwords should expire',
        Product      = 'ad',
        Feature      = 'account-security',
        Area         = 'privileged-access',
        ResourceType = 'User',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1078.002'),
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

    $rows = foreach ($account in Get-AdsecTier0Account -Attributes 'pwdLastSet') {
        if ((Get-AdsecObjectClass -Entry $account) -notin 'user', 'inetOrgPerson') { continue }
        if ((Test-AdsecUacFlag -Entry $account -Flag 0x2) -or -not (Test-AdsecUacFlag -Entry $account -Flag 0x10000)) { continue }
        New-AdsecAccountRow -Entry $account -NoDistinguishedName -Column ([ordered]@{
                'Tier 0 through'    = $account.Via
                'Password last set' = Format-AdsecDate (ConvertFrom-AdsecFileTime $account.pwdLastSet)
            })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.3001' -Rows $rows `
        -PassSummary 'Well done. No enabled Tier 0 user account has a password that never expires.' `
        -FailSummary '{0} enabled Tier 0 user account(s) have a password that never expires.')
}
