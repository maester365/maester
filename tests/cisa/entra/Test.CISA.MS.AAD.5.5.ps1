function Test-MtCisaAppPasswordAddition {
    [MaesterTest(
        Id = 'CISA.MS.AAD.5.5',
        Title = 'Application password addition should be blocked.',
        Product = 'entra',
        Feature = 'applications',
        Area = 'applications',
        ResourceType = 'Tenant',
        Severity = 'Medium',
        UserImpact = 'Low',
        ImplementationCost = 'Medium',
        Mitre = 'T1098.001',
        Control = 'cisa-scuba:MS.AAD.5.5',
        Service = 'Graph',
        Permission = ('Graph:Scope:Policy.Read.All', 'Graph:Scope:Application.Read.All'),
        Author = 'julien-ly'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    return Test-MtAppCredentialRestriction -Restriction passwordAddition
}
