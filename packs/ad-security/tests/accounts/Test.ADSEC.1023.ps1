function Test-MtAdsecTier0Mail {
    <#
    .SYNOPSIS
    Lists enabled Tier 0 user accounts with the mail attribute set.
    #>
    [MaesterTest(
        Id           = 'ADSEC.1023',
        Title        = 'Tier 0 user accounts should not have an email address',
        Product      = 'ad',
        Feature      = 'users',
        Area         = 'privileged-access',
        ResourceType = 'User',
        Severity     = 'Low',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1566'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:user:ReadProperty'),
        Tag          = ('ADSEC', 'Accounts')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $privileged = Get-AdsecPrivilegedPrincipal
    if ($null -eq $privileged) { return (Complete-AdsecInvestigate -Reason 'The privileged groups could not be read, so Tier 0 principals cannot be told apart from others.') }
    $rows = foreach ($account in Get-AdsecTier0Account -Attributes 'mail') {
        if ((Get-AdsecObjectClass -Entry $account) -notin 'user', 'inetOrgPerson') { continue }
        if (Test-AdsecUacFlag -Entry $account -Flag 0x2) { continue }
        if (-not $account.mail) { continue }
        New-AdsecAccountRow -Entry $account -Column ([ordered]@{ Mail = [string]$account.mail; Via = $account.Via })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.1023' -Rows $rows `
        -PassSummary 'Well done. No enabled Tier 0 user account has an email address.' `
        -FailSummary '{0} enabled Tier 0 user account(s) have an email address.')
}
