function Test-MtAdsecDomainControllerResourceDelegation {
    <#
    .SYNOPSIS
    Checks that msDS-AllowedToActOnBehalfOfOtherIdentity is empty on every domain controller account.
    #>
    [MaesterTest(
        Id           = 'ADSEC.2007',
        Title        = 'Domain controllers should not allow resource-based constrained delegation',
        Product      = 'ad',
        Feature      = 'domain-controllers',
        Area         = 'privileged-access',
        ResourceType = 'DomainController',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
        Mitre        = ('T1558'),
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

    $controllers = @(Get-AdsecDomainController)
    if ($controllers.Count -eq 0) { return (Complete-AdsecInvestigate -Reason 'No domain controller computer account could be read.') }
    $rows = foreach ($dc in $controllers | Where-Object { $null -ne $_.'msDS-AllowedToActOnBehalfOfOtherIdentity' }) {
        $trustees = @(Get-AdsecAllowedToActTrustee -Value $dc.'msDS-AllowedToActOnBehalfOfOtherIdentity')
        New-AdsecAccountRow -Entry $dc -Label 'Domain controller' -Column ([ordered]@{ 'Allowed to delegate' = if ($trustees.Count) { Format-AdsecList -Value $trustees } else { '(set, no allow entries)' } })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.2007' -Rows $rows `
        -PassSummary 'Well done. No domain controller allows resource-based constrained delegation.' `
        -FailSummary '{0} domain controller(s) allow resource-based constrained delegation, so the principals listed can act as any user towards them.')
}
