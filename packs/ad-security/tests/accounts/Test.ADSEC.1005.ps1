function Test-MtAdsecPasswordNeverExpires {
    <#
    .SYNOPSIS
    Lists enabled user accounts whose password never expires.
    #>
    [MaesterTest(
        Id           = 'ADSEC.1005',
        Title        = 'User account passwords should expire',
        Product      = 'ad',
        Feature      = 'users',
        Area         = 'authentication',
        ResourceType = 'User',
        Severity     = 'Medium',
        UserImpact   = 'Medium',
        ImplementationCost = 'Medium',
        Mitre        = ('T1078.002'),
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

    # userAccountControl 0x10000 (65536) is DONT_EXPIRE_PASSWORD.
    $filter = '(&(objectCategory=person)(objectClass=user)(userAccountControl:1.2.840.113556.1.4.803:=65536)(!(userAccountControl:1.2.840.113556.1.4.803:=2)))'
    $rows = foreach ($account in Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $filter -Attributes 'sAMAccountName', 'pwdLastSet', 'lastLogonTimestamp', 'objectSid') {
        New-AdsecAccountRow -Entry $account -Column ([ordered]@{
                'Password last set' = Format-AdsecDate (ConvertFrom-AdsecFileTime $account.pwdLastSet)
                'Last sign-in'      = Format-AdsecDate (ConvertFrom-AdsecFileTime $account.lastLogonTimestamp)
            })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.1005' -Rows $rows `
        -PassSummary 'Well done. No enabled user account has a password that never expires.' `
        -FailSummary '{0} enabled user account(s) have a password that never expires.')
}
