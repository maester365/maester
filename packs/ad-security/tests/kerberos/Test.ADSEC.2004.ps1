function Test-MtAdsecDelegationToKrbtgt {
    <#
    .SYNOPSIS
    Lists accounts whose constrained delegation targets the krbtgt or kadmin service.
    #>
    [MaesterTest(
        Id           = 'ADSEC.2004',
        Title        = 'No account should be allowed to delegate to the krbtgt service',
        Product      = 'ad',
        Feature      = 'account-security',
        Area         = 'privileged-access',
        ResourceType = 'User',
        Severity     = 'Critical',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1558.001'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:user:ReadProperty'),
        Tag          = ('ADSEC', 'Kerberos')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $filter = '(|(msDS-AllowedToDelegateTo=krbtgt/*)(msDS-AllowedToDelegateTo=kadmin/*))'
    $rows = foreach ($account in Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $filter -Attributes 'sAMAccountName', 'userAccountControl', 'msDS-AllowedToDelegateTo', 'objectSid') {
        $targets = @(@($account.'msDS-AllowedToDelegateTo') | Where-Object { $_ -match '^(krbtgt|kadmin)/' })
        New-AdsecAccountRow -Entry $account -Column ([ordered]@{
                Targets = Format-AdsecList -Value $targets
                Enabled = if (Test-AdsecUacFlag -Entry $account -Flag 0x2) { 'No' } else { 'Yes' }
            })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.2004' -Rows $rows `
        -PassSummary 'Well done. No account can delegate to the krbtgt service.' `
        -FailSummary '{0} account(s) can delegate to the krbtgt service, which lets them obtain tickets as any user.')
}
