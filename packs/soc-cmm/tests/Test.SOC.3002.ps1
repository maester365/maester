function Test-MtSocCmmPeopleDomain {
    <#
    .SYNOPSIS
    Validates SOC-CMM People domain attestations for freshness, evidence links, and target maturity level.
    #>
    [MaesterTest(
        Id                 = 'SOC.3002',
        Title              = 'SOC-CMM People domain controls are attested, evidenced, and reviewed on schedule.',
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
        Tag                = ('SOC-CMM', 'SOC-CMM-People'),
        Author             = 'jusso-dev'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    return (Invoke-MtSocAttestationDomainCheck -Domain 'People')
}
