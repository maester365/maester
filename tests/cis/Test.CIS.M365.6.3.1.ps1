function Test-MtCisUserCannotInstallOutlookAddIn {
    <#
    .SYNOPSIS
        Checks that the default role assignment policy does not let users install Outlook add-ins.

    .DESCRIPTION
        Checks that the default role assignment policy does not include the roles that let users install their own apps: My Custom Apps, My Marketplace Apps and My ReadWriteMailbox Apps. Custom role assignment policies are not evaluated, as in the CIS audit procedure.
        CIS Microsoft 365 Foundations Benchmark v7.0.0 (6.3.1, L2)

        MT.1041 checks the same roles on the same policy, so this test runs that check (Test-MtExoOutlookAddin).

    .EXAMPLE
        Test-MtCisUserCannotInstallOutlookAddIn

        Returns true if the default role assignment policy assigns none of the add-in installation roles.

    .LINK
        https://maester.dev/docs/tests/CIS.M365.6.3.1
    #>
    [MaesterTest(
        Id = 'CIS.M365.6.3.1',
        Title = 'Ensure users installing Outlook add-ins is not allowed',
        Product = 'exchange',
        Feature = 'outlook',
        Area = 'applications',
        ResourceType = 'Policy',
        Severity = 'Medium',
        UserImpact = 'Medium',
        ImplementationCost = 'Low',
        Mitre = ('T1137.006', 'T1114.002'),
        Control = ('cis-m365:6.3.1', 'nist-800-53-r5:CM-7', 'secure-score:exo_outlookaddins'),
        Service = 'ExchangeOnline',
        Author = 'JeremyFinney-lgtm'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    return Test-MtExoOutlookAddin
}
