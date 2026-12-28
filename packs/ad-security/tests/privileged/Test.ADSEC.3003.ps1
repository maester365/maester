function Test-MtAdsecInactivePrivilegedAccount {
    <#
    .SYNOPSIS
    Lists enabled Tier 0 user accounts that have not signed in for ADSEC.InactiveDays.
    #>
    [MaesterTest(
        Id           = 'ADSEC.3003',
        Title        = 'Privileged accounts should be removed or disabled when not used',
        Product      = 'ad',
        Feature      = 'account-security',
        Area         = 'privileged-access',
        ResourceType = 'User',
        Severity     = 'Medium',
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

    $days = Get-AdsecSettingNumber -Name 'ADSEC.InactiveDays' -Default 45
    $rows = foreach ($account in Get-AdsecTier0Account -Attributes 'lastLogonTimestamp', 'whenCreated') {
        if ((Get-AdsecObjectClass -Entry $account) -notin 'user', 'inetOrgPerson' -or (Test-AdsecUacFlag -Entry $account -Flag 0x2)) { continue }
        $created = ConvertFrom-AdsecGeneralizedTime $account.whenCreated
        if ($created -and (Get-AdsecAgeDays $created) -le 14) { continue }
        $last = ConvertFrom-AdsecFileTime $account.lastLogonTimestamp
        $age = Get-AdsecAgeDays $last
        if ($null -ne $age -and $age -le $days) { continue }
        New-AdsecAccountRow -Entry $account -NoDistinguishedName -Column ([ordered]@{
                'Tier 0 through' = $account.Via
                'Last sign-in'   = Format-AdsecDate $last
                Created          = Format-AdsecDate $created -Empty ''
            })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.3003' -Rows $rows `
        -PassSummary "Well done. Every enabled Tier 0 user account has signed in within the last $days days." `
        -FailSummary "{0} enabled Tier 0 user account(s) have not signed in for more than $days days.")
}
