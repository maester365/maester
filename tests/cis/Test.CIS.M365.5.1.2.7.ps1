function Test-MtCisEmailBasedSubscriptionSignUpDisabled {
    <#
    .SYNOPSIS
        Checks that users cannot sign up for email-based subscriptions themselves.

    .DESCRIPTION
        The benchmark's audit reads policies/authorizationPolicy and verifies that allowedToSignUpEmailBasedSubscriptions
        is False. EIDSCA.AP05 checks the same setting, so this test runs that check (Test-MtCheckEidscaAP05).
        CIS Microsoft 365 Foundations Benchmark v8.0.0 (5.1.2.7, L1)

    .EXAMPLE
        Test-MtCisEmailBasedSubscriptionSignUpDisabled

        Returns true if self-service sign-up for email-based subscriptions is disabled.

    .LINK
        https://maester.dev/docs/tests/CIS.M365.5.1.2.7
    #>
    [MaesterTest(
        Id = 'CIS.M365.5.1.2.7',
        Title = 'Ensure self-service sign-up for email-based subscriptions is disabled',
        Product = 'entra',
        Feature = 'user-settings',
        Area = 'access-control',
        ResourceType = 'Tenant',
        Severity = 'Medium',
        UserImpact = 'Low',
        ImplementationCost = 'Low',
        Mitre = 'None',
        Control = 'cis-m365:5.1.2.7',
        Service = 'Graph',
        Author = 'royklo'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    return Test-MtCheckEidscaAP05
}
