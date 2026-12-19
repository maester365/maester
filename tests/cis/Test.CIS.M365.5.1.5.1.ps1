function Test-MtCisEnsureUserConsentToAppsDisallowed {
    <#
    .SYNOPSIS
        Checks if user consent to applications is disallowed.

    .DESCRIPTION
        Users should not be allowed to consent to applications. Fails when any permission grant policy assigned to the
        default user role starts with ManagePermissionGrantsForSelf., which includes the Microsoft-managed default
        (microsoft-user-default-recommended). Policies for resource-specific consent (ManagePermissionGrantsForOwnedResource.)
        are not evaluated.
        CIS Microsoft 365 Foundations Benchmark v8.0.0 (5.1.5.1, L2)

        The remediation, Do not allow user consent, leaves no ManagePermissionGrantsForSelf policy assigned.
        CISA.MS.AAD.5.2 checks the same setting, so this test runs that check (Test-MtCisaAppUserConsent). Every
        other option fails, including microsoft-user-default-recommended ("Let Microsoft manage your consent settings").

    .EXAMPLE
        Test-MtCisEnsureUserConsentToAppsDisallowed

        Returns true if users are not allowed to consent to applications.

    .LINK
        https://maester.dev/docs/commands/Test-MtCisEnsureUserConsentToAppsDisallowed
    #>
    [MaesterTest(
        Id = 'CIS.M365.5.1.5.1',
        Title = 'Ensure user consent to apps accessing company data on their behalf is not allowed',
        Product = 'entra',
        Feature = 'app-consent',
        Area = 'applications',
        ResourceType = 'Tenant',
        Severity = 'High',
        UserImpact = 'Medium',
        ImplementationCost = 'Low',
        Mitre = ('T1528', 'T1566.002'),
        Control = ('cis-m365:5.1.5.1', 'nist-800-53-r5:AC-6(10)', 'nist-800-53-r5:CM-5'),
        Service = 'Graph',
        Author = 'oed-metzb',
        Contributor = 'Mynster9361'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    return Test-MtCisaAppUserConsent
}
