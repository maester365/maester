function Test-MtSocCmmProcessDomain {
    <#
    .SYNOPSIS
    Validates SOC-CMM Process domain attestations for freshness, evidence links, and target maturity level.
    #>
    [MaesterTest(
        Id                 = 'SOC.3003',
        Title              = 'SOC-CMM Process domain controls are attested, evidenced, and reviewed on schedule.',
        Product            = 'azure',
        RelatedProduct     = 'defender',
        Feature            = 'sentinel',
        Area               = 'logging-and-detection',
        ResourceType       = 'Tenant',
        Severity           = 'Low',
        UserImpact         = 'Low',
        ImplementationCost = 'Low',
        Mitre              = 'None',
        Service            = 'None',
        Tag                = ('SOC-CMM', 'SOC-CMM-Process'),
        Author             = 'jusso-dev'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    return (Invoke-MtSocAttestationDomainCheck -Domain 'Process')
}
