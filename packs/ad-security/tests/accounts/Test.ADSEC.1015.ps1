function Test-MtAdsecBuiltinAdminRecentlyUsed {
    <#
    .SYNOPSIS
    Checks whether the built-in domain Administrator account has signed in during the last 14 days.
    #>
    [MaesterTest(
        Id           = 'ADSEC.1015',
        Title        = 'The built-in Administrator account should not be used day to day',
        Product      = 'ad',
        Feature      = 'users',
        Area         = 'privileged-access',
        ResourceType = 'User',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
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

    $admin = Get-AdsecObjectByRid -Rid 500 -Attributes 'lastLogonTimestamp', 'userAccountControl'
    if ($null -eq $admin) { return (Complete-AdsecInvestigate -Reason 'The built-in Administrator account (relative ID 500) could not be read.') }
    $last = ConvertFrom-AdsecFileTime $admin.lastLogonTimestamp
    $age = Get-AdsecAgeDays $last
    $rows = if ($null -ne $age -and $age -le 14) {
        New-AdsecAccountRow -Entry $admin -Column ([ordered]@{ 'Last sign-in' = Format-AdsecDate $last; 'Days ago' = $age })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.1015' -Rows $rows `
        -PassSummary 'Well done. The built-in Administrator account has not signed in during the last 14 days.' `
        -FailSummary 'The built-in Administrator account signed in during the last 14 days.')
}
