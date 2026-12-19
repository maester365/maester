function Test-MtCisEntraAdminCenterRestricted {
    <#
    .SYNOPSIS
        Checks that non-administrators cannot load the Microsoft Entra admin center.

    .DESCRIPTION
        Reads the Microsoft Entra admin center experience setting and passes when restrictNonAdminAccess is true. A tenant
        that never changed the setting has no setting object (404) and gets the default, No, which fails. The beta
        endpoint has no Microsoft Graph permission: only a signed-in Global Administrator can read it, so the test is
        skipped when the request is not authorized.
        CIS Microsoft 365 Foundations Benchmark v8.0.0 (5.1.2.4, L1)

    .EXAMPLE
        Test-MtCisEntraAdminCenterRestricted

        Returns true if access to the Microsoft Entra admin center is restricted to administrators.

    .LINK
        https://maester.dev/docs/tests/CIS.M365.5.1.2.4
    #>
    [MaesterTest(
        Id = 'CIS.M365.5.1.2.4',
        Title = 'Ensure access to the Entra admin center is restricted',
        Product = 'entra',
        Feature = 'user-settings',
        Area = 'access-control',
        ResourceType = 'Tenant',
        Severity = 'Low',
        UserImpact = 'Low',
        ImplementationCost = 'Low',
        Mitre = ('T1087.004', 'T1069.003'),
        Control = ('cis-m365:5.1.2.4', 'nist-800-53-r5:AC-6'),
        Service = 'Graph',
        Permission = 'Graph:Role:Global Administrator',
        Author = 'royklo'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    Write-Verbose 'Getting the Microsoft Entra admin center setting...'
    $setting = $null
    try {
        $setting = Invoke-MtGraphRequest -RelativeUri 'admin/entra/uxSetting' -ApiVersion beta
    } catch {
        # A tenant that never changed the setting has no setting object (404); the default (No) applies.
        if (-not (Test-MtGraphNotFoundError -ErrorRecord $_)) {
            # Only a signed-in Global Administrator can read the setting. Throttling and server errors still fail.
            if (Test-MtGraphUnavailableError -ErrorRecord $_) {
                Add-MtTestResultDetail -SkippedBecause NotAuthorized
                return $null
            }
            throw
        }
    }

    $testResult = $setting.restrictNonAdminAccess -eq $true
    $link = 'https://entra.microsoft.com/#view/Microsoft_AAD_UsersAndTenants/UserManagementMenuBlade/~/UserSettings'
    $value = if ($null -eq $setting) { 'Not set (default: No)' } elseif ($testResult) { 'Yes' } else { 'No' }

    $testResultMarkdown = if ($testResult) {
        "Well done. Non-administrators cannot load the Microsoft Entra admin center.`n`n"
    } else {
        "Non-administrators can load the Microsoft Entra admin center and browse the directory there. Set **Restrict access to Microsoft Entra admin center** to **Yes** in [User settings]($link).`n`n"
    }
    $testResultMarkdown += "| Setting | Value | Result |`n| --- | --- | --- |`n"
    $testResultMarkdown += "| Restrict access to Microsoft Entra admin center | $value | $(if ($testResult) { '✅ Pass' } else { '❌ Fail' }) |`n"

    Add-MtTestResultDetail -Result $testResultMarkdown
    return $testResult
}
