function Test-MtAdsecStaleGmsaPassword {
    <#
    .SYNOPSIS
    Lists enabled gMSAs whose password is older than twice their rotation interval.
    #>
    [MaesterTest(
        Id           = 'ADSEC.1016',
        Title        = 'Group managed service accounts should rotate their password',
        Product      = 'ad',
        Feature      = 'account-security',
        Area         = 'authentication',
        ResourceType = 'User',
        Severity     = 'Medium',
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

    $filter = '(&(objectClass=msDS-GroupManagedServiceAccount)(!(userAccountControl:1.2.840.113556.1.4.803:=2)))'
    $rows = foreach ($account in Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $filter -Attributes 'sAMAccountName', 'pwdLastSet', 'msDS-ManagedPasswordInterval', 'objectSid') {
        $interval = if ($account.'msDS-ManagedPasswordInterval') { [int]$account.'msDS-ManagedPasswordInterval' } else { 30 }
        $set = ConvertFrom-AdsecFileTime $account.pwdLastSet
        $age = Get-AdsecAgeDays $set
        if ($null -ne $age -and $age -le [math]::Max(2 * $interval, 60)) { continue }
        New-AdsecAccountRow -Entry $account -Column ([ordered]@{
                'Password last set'      = Format-AdsecDate $set
                'Age (days)'             = $age
                'Rotation interval (days)' = $interval
            })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.1016' -Rows $rows `
        -PassSummary 'Well done. Every enabled group managed service account has rotated its password on time.' `
        -FailSummary '{0} enabled group managed service account(s) have not rotated their password for more than twice their rotation interval.')
}
