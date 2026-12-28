function Test-MtCisaAppPasswordLifetime {
    [MaesterTest(
        Id = 'CISA.MS.AAD.5.6',
        Title = 'Application password lifetime should be restricted to 180 days or less.',
        Product = 'entra',
        Feature = 'applications',
        Area = 'applications',
        ResourceType = 'Tenant',
        Severity = 'Medium',
        UserImpact = 'Low',
        ImplementationCost = 'Medium',
        Mitre = 'T1098.001',
        Control = 'cisa-scuba:MS.AAD.5.6',
        Service = 'Graph',
        Permission = ('Graph:Scope:Policy.Read.All', 'Graph:Scope:Application.Read.All'),
        Author = 'julien-ly'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    return Test-MtAppCredentialRestriction -Restriction passwordLifetime -MaxDays 181 -AllowPasswordBlock
}
