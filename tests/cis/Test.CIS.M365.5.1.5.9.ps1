function Test-MtCisMicrosoftAdminAppAssignmentRequired {
    <#
    .SYNOPSIS
        Checks that Microsoft administrative and developer applications require user assignment.

    .DESCRIPTION
        CIS lists eleven Microsoft applications that sign in with broad delegated permissions (Azure CLI, Azure
        PowerShell, Microsoft Graph Command Line Tools, Exchange, SharePoint, Teams and Rights Management PowerShell,
        the legacy Azure AD PowerShell module and Visual Studio / Visual Studio Code). Each must have a service principal
        in the tenant, and each service principal must require assignment or be disabled.
        MT.1186 checks the same setting for its own list of applications, so this test runs that check
        (Test-MtHighPrivilegeServicePrincipalsForAllUsers) with the CIS list and accepts disabled service principals.
        CIS Microsoft 365 Foundations Benchmark v8.0.0 (5.1.5.9, L2)

    .EXAMPLE
        Test-MtCisMicrosoftAdminAppAssignmentRequired

        Returns true if every listed application has a service principal that requires assignment or is disabled.

    .LINK
        https://maester.dev/docs/tests/CIS.M365.5.1.5.9
    #>
    [MaesterTest(
        Id = 'CIS.M365.5.1.5.9',
        Title = 'Ensure user assignment is required for Microsoft administrative and developer applications',
        Product = 'entra',
        Feature = 'applications',
        Area = 'applications',
        ResourceType = 'ServicePrincipal',
        Severity = 'Medium',
        UserImpact = 'Medium',
        ImplementationCost = 'Medium',
        Mitre = ('T1059.009', 'T1087.004', 'T1526'),
        Control = ('cis-m365:5.1.5.9', 'nist-800-53-r5:AC-3', 'nist-800-53-r5:AC-6'),
        Service = 'Graph',
        Author = 'royklo'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # The application IDs CIS lists.
        [string[]] $MonitoredAppIds = @(
            '04b07795-8ddb-461a-bbee-02f9e1bf7b46',
            '1950a258-227b-4e31-a9cf-717495945fc2',
            '9bc3ab49-b65d-410a-85ad-de819febfddc',
            '90f610bf-206d-4950-b61d-37fa6fd1b224',
            '1b730954-1685-4b74-9bfd-dac224a7b894',
            'fb78d390-0c51-40cd-8e17-fdbfab77341b',
            '12128f48-ec9e-42f0-b203-ea49fb6af367',
            '872cd9fa-d31f-45e0-9eab-6e460a02d1f1',
            '04f0c124-f2bc-4f59-8241-bf6df9866bbd',
            'aebc6443-996d-45c2-90f0-388ff96faa56',
            '14d82eec-204b-4c2f-b7e8-296a70dab67e'
        )
    )

    return Test-MtHighPrivilegeServicePrincipalsForAllUsers -MonitoredAppIds $MonitoredAppIds -AcceptDisabled
}
