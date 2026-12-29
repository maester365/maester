function Test-MtAdsecMachineAccountQuota {
    <#
    .SYNOPSIS
    Checks that ms-DS-MachineAccountQuota on the domain is 0.
    #>
    [MaesterTest(
        Id           = 'ADSEC.7002',
        Title        = 'Ordinary users should not be able to add computers to the domain',
        Product      = 'ad',
        Feature      = 'domain-and-forest',
        Area         = 'access-control',
        ResourceType = 'Tenant',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
        Mitre        = ('T1136.002'),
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
    $rows = if ($null -eq $domain.MachineAccountQuota -or $domain.MachineAccountQuota -gt 0) {
        [pscustomobject]@{ Setting = 'ms-DS-MachineAccountQuota'; Value = if ($null -eq $domain.MachineAccountQuota) { 'Not set' } else { $domain.MachineAccountQuota } }
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.7002' -Rows $rows `
        -PassSummary 'Well done. The machine account quota is 0, so users cannot add computers to the domain on their own.' `
        -FailSummary 'Every user can create computer accounts in the domain (machine account quota above 0).')
}
