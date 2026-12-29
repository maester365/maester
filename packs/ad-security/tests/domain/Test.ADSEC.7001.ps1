function Test-MtAdsecFunctionalLevel {
    <#
    .SYNOPSIS
    Checks that the domain and forest functional levels are at least Windows Server 2016.
    #>
    [MaesterTest(
        Id           = 'ADSEC.7001',
        Title        = 'The domain and forest functional levels should be Windows Server 2016 or later',
        Product      = 'ad',
        Feature      = 'domain-and-forest',
        Area         = 'infrastructure',
        ResourceType = 'Tenant',
        Severity     = 'Low',
        UserImpact   = 'Low',
        ImplementationCost = 'High',
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:user:ReadProperty'),
        Tag          = ('ADSEC', 'Domain')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $domain = Get-AdsecDomainObject
    if ($null -eq $domain) { return (Complete-AdsecInvestigate -Reason 'The domain object could not be read.') }
    $rows = @(
        if ($null -eq $domain.FunctionalLevel -or $domain.FunctionalLevel -lt 7) { [pscustomobject]@{ Scope = 'Domain'; Name = $context.Domain; 'Functional level' = ConvertFrom-AdsecFunctionalLevel -Value $domain.FunctionalLevel } }
        if ($null -eq $domain.ForestFunctionalLevel -or $domain.ForestFunctionalLevel -lt 7) { [pscustomobject]@{ Scope = 'Forest'; Name = $context.Forest; 'Functional level' = ConvertFrom-AdsecFunctionalLevel -Value $domain.ForestFunctionalLevel } }
    )
    return (Complete-AdsecCheck -TestId 'ADSEC.7001' -Rows $rows `
        -PassSummary ('Well done. The domain is at ' + (ConvertFrom-AdsecFunctionalLevel -Value $domain.FunctionalLevel) + ' and the forest at ' + (ConvertFrom-AdsecFunctionalLevel -Value $domain.ForestFunctionalLevel) + ' functional level.') `
        -FailSummary 'The functional level is below Windows Server 2016 for {0} of the domain and forest.')
}
