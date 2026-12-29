function Test-MtAdsecDomainControllerRedundancy {
    <#
    .SYNOPSIS
    Checks that the connected domain has at least two enabled writable domain controllers.
    #>
    [MaesterTest(
        Id           = 'ADSEC.7028',
        Title        = 'The domain should have at least two writable domain controllers',
        Product      = 'ad',
        Feature      = 'domain-controllers',
        Area         = 'infrastructure',
        ResourceType = 'DomainController',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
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

    $controllers = @(Get-AdsecDomainController)
    if ($controllers.Count -eq 0) { return (Complete-AdsecInvestigate -Reason 'No domain controller accounts could be read.') }
    $writable = @($controllers | Where-Object { -not $_.IsReadOnly -and -not (Test-AdsecUacFlag -Entry $_ -Flag 0x2) })
    $rows = if ($writable.Count -lt 2) {
        [pscustomobject]@{ Domain = $context.Domain; 'Writable domain controllers' = $writable.Count; Names = (@($writable | ForEach-Object { $_.ShortName }) -join ', ') }
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.7028' -Rows $rows `
        -PassSummary "Well done. The domain has $($writable.Count) writable domain controllers." `
        -FailSummary 'The domain has fewer than two writable domain controllers.')
}
