function Test-MtCisaAppCertificateLifetime {
    [MaesterTest(
        Id = 'CISA.MS.AAD.5.7',
        Title = 'Application certificate lifetime should be restricted to 365 days or less.',
        Product = 'entra',
        Feature = 'applications',
        Area = 'applications',
        ResourceType = 'Tenant',
        Severity = 'Medium',
        UserImpact = 'Low',
        ImplementationCost = 'Medium',
        Mitre = 'T1098.001',
        Control = 'cisa-scuba:MS.AAD.5.7',
        Service = 'Graph',
        Permission = ('Graph:Scope:Policy.Read.All', 'Graph:Scope:Application.Read.All'),
        Author = 'julien-ly'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    return Test-MtAppCredentialRestriction -Restriction asymmetricKeyLifetime -MaxDays 366
}
