function Test-MtAdsecStaleUserPassword {
    <#
    .SYNOPSIS
    Lists enabled user accounts whose password is older than ADSEC.StalePasswordDays.
    #>
    [MaesterTest(
        Id           = 'ADSEC.1006',
        Title        = 'User account passwords should have been changed recently',
        Product      = 'ad',
        Feature      = 'users',
        Area         = 'authentication',
        ResourceType = 'User',
        Severity     = 'Low',
        UserImpact   = 'Low',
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

    $days = Get-AdsecSettingNumber -Name 'ADSEC.StalePasswordDays' -Default 1095
    $threshold = Get-AdsecFileTimeThreshold -Days $days
    $filter = "(&(objectCategory=person)(objectClass=user)(!(userAccountControl:1.2.840.113556.1.4.803:=2))(pwdLastSet>=1)(pwdLastSet<=$threshold))"
    $rows = foreach ($account in Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $filter -Attributes 'sAMAccountName', 'pwdLastSet', 'lastLogonTimestamp', 'objectSid') {
        $set = ConvertFrom-AdsecFileTime $account.pwdLastSet
        New-AdsecAccountRow -Entry $account -Column ([ordered]@{
                'Password last set' = Format-AdsecDate $set
                'Age (days)'        = Get-AdsecAgeDays $set
                'Last sign-in'      = Format-AdsecDate (ConvertFrom-AdsecFileTime $account.lastLogonTimestamp)
            })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.1006' -Rows $rows `
        -PassSummary "Well done. Every enabled user account has changed its password in the last $days days." `
        -FailSummary "{0} enabled user account(s) have not changed their password in more than $days days.")
}
