function Test-MtAdsecStalePrivilegedPassword {
    <#
    .SYNOPSIS
    Lists enabled Tier 0 user accounts whose password is older than ADSEC.AdminPasswordDays.
    #>
    [MaesterTest(
        Id           = 'ADSEC.3002',
        Title        = 'Privileged account passwords should have been changed recently',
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

    $days = Get-AdsecSettingNumber -Name 'ADSEC.AdminPasswordDays' -Default 1095
    $rows = foreach ($account in Get-AdsecTier0Account -Attributes 'pwdLastSet') {
        if ((Get-AdsecObjectClass -Entry $account) -notin 'user', 'inetOrgPerson' -or (Test-AdsecUacFlag -Entry $account -Flag 0x2)) { continue }
        $set = ConvertFrom-AdsecFileTime $account.pwdLastSet
        $age = Get-AdsecAgeDays $set
        if ($null -ne $age -and $age -le $days) { continue }
        New-AdsecAccountRow -Entry $account -NoDistinguishedName -Column ([ordered]@{
                'Tier 0 through'    = $account.Via
                'Password last set' = Format-AdsecDate $set
                'Age (days)'        = $age
            })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.3002' -Rows $rows `
        -PassSummary "Well done. Every enabled Tier 0 user account has changed its password in the last $days days." `
        -FailSummary "{0} enabled Tier 0 user account(s) have not changed their password in more than $days days.")
}
