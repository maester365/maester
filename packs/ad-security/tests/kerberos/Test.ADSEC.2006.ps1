function Test-MtAdsecKrbtgtResourceDelegation {
    <#
    .SYNOPSIS
    Checks that msDS-AllowedToActOnBehalfOfOtherIdentity is empty on the krbtgt account.
    #>
    [MaesterTest(
        Id           = 'ADSEC.2006',
        Title        = 'The krbtgt account should not allow resource-based constrained delegation',
        Product      = 'ad',
        Feature      = 'account-security',
        Area         = 'privileged-access',
        ResourceType = 'User',
        Severity     = 'Critical',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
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

    $krbtgt = Get-AdsecObjectByRid -Rid 502 -Attributes 'msDS-AllowedToActOnBehalfOfOtherIdentity'
    if ($null -eq $krbtgt) { return (Complete-AdsecInvestigate -Reason 'The krbtgt account (relative ID 502) could not be read.') }
    $trustees = @(Get-AdsecAllowedToActTrustee -Value $krbtgt.'msDS-AllowedToActOnBehalfOfOtherIdentity')
    $rows = if ($null -ne $krbtgt.'msDS-AllowedToActOnBehalfOfOtherIdentity') {
        New-AdsecAccountRow -Entry $krbtgt -Column ([ordered]@{ 'Allowed to delegate' = if ($trustees.Count) { Format-AdsecList -Value $trustees } else { '(set, no allow entries)' } })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.2006' -Rows $rows `
        -PassSummary 'Well done. The krbtgt account does not allow resource-based constrained delegation.' `
        -FailSummary 'The krbtgt account allows resource-based constrained delegation, which lets the principals listed obtain tickets as any user.')
}
