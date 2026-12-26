function Test-MtCisAdminSelfServicePasswordResetDisabled {
    <#
    .SYNOPSIS
        Checks that self-service password reset is disabled for administrators.

    .DESCRIPTION
        The benchmark's audit reads policies/authorizationPolicy and verifies that allowedToUseSSPR is False.
        EIDSCA.AP01 checks the same setting, so this test runs that check (Test-MtCheckEidscaAP01).
        CIS Microsoft 365 Foundations Benchmark v8.0.0 (5.2.4.6, L1)

    .EXAMPLE
        Test-MtCisAdminSelfServicePasswordResetDisabled

        Returns true if administrators cannot use self-service password reset.

    .LINK
        https://maester.dev/docs/tests/CIS.M365.5.2.4.6
    #>
    [MaesterTest(
        Id = 'CIS.M365.5.2.4.6',
        Title = 'Ensure self-service password reset is disabled for administrators',
        Product = 'entra',
        Feature = 'user-settings',
        Area = 'privileged-access',
        ResourceType = 'Tenant',
        Severity = 'High',
        UserImpact = 'Low',
        ImplementationCost = 'Low',
        Mitre = 'T1098',
        Control = ('cis-m365:5.2.4.6', 'nist-800-53-r5:IA-5'),
        Service = 'Graph',
        Author = 'royklo'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    return Test-MtCheckEidscaAP01
}
