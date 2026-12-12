function Test-MtSocCmmBusinessDomain {
    <#
    .SYNOPSIS
    Validates SOC-CMM Business domain attestations for freshness, evidence links, and target maturity level.
    #>
    [MaesterTest(
        Id                 = 'SOC.3001',
        Title              = 'SOC-CMM Business domain controls are attested, evidenced, and reviewed on schedule.',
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
        Tag                = ('SOC-CMM', 'SOC-CMM-Business'),
        Author             = 'jusso-dev'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    return (Invoke-MtSocAttestationDomainCheck -Domain 'Business')
}
