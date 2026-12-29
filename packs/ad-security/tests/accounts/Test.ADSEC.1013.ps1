function Test-MtAdsecStaleSmartCardPassword {
    <#
    .SYNOPSIS
    Lists enabled smart-card-only accounts whose password is older than ADSEC.StalePasswordDays.
    #>
    [MaesterTest(
        Id           = 'ADSEC.1013',
        Title        = 'Smart card accounts should have their hidden password rotated',
        Product      = 'ad',
        Feature      = 'account-security',
        Area         = 'authentication',
        ResourceType = 'User',
        Severity     = 'Low',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1550.002'),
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
    # userAccountControl 0x40000 (262144) is SMARTCARD_REQUIRED.
    $filter = "(&(objectClass=user)(userAccountControl:1.2.840.113556.1.4.803:=262144)(!(userAccountControl:1.2.840.113556.1.4.803:=2))(pwdLastSet<=$threshold))"
    $rows = foreach ($account in Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $filter -Attributes 'sAMAccountName', 'pwdLastSet', 'objectSid') {
        $set = ConvertFrom-AdsecFileTime $account.pwdLastSet
        New-AdsecAccountRow -Entry $account -Column ([ordered]@{ 'Password last set' = Format-AdsecDate $set; 'Age (days)' = Get-AdsecAgeDays $set })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.1013' -Rows $rows `
        -PassSummary "Well done. Every enabled smart-card-only account has had its password changed in the last $days days." `
        -FailSummary "{0} enabled smart-card-only account(s) have kept the same hidden password for more than $days days.")
}
