function Test-MtAdsecStaleDomainControllerPassword {
    <#
    .SYNOPSIS
    Lists domain controller accounts whose password is older than 45 days.
    #>
    [MaesterTest(
        Id           = 'ADSEC.7010',
        Title        = 'Domain controller account passwords should change regularly',
        Product      = 'ad',
        Feature      = 'domain-controllers',
        Area         = 'authentication',
        ResourceType = 'DomainController',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
        Mitre        = ('T1078.002'),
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
    if ($controllers.Count -eq 0) { return (Complete-AdsecInvestigate -Reason 'No domain controller computer account could be read.') }
    $rows = foreach ($dc in $controllers) {
        $set = ConvertFrom-AdsecFileTime $dc.pwdLastSet
        $age = Get-AdsecAgeDays $set
        if ($null -ne $age -and $age -le 45) { continue }
        New-AdsecAccountRow -Entry $dc -Label 'Domain controller' -Column ([ordered]@{ 'Password last set' = Format-AdsecDate $set; 'Age (days)' = $age })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.7010' -Rows $rows `
        -PassSummary 'Well done. Every domain controller has changed its account password in the last 45 days.' `
        -FailSummary '{0} domain controller account(s) have not changed their password for more than 45 days.')
}
