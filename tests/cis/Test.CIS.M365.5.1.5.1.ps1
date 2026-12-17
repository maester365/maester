function Test-MtCisEnsureUserConsentToAppsDisallowed {
    <#
    .SYNOPSIS
        Checks if user consent to applications is disallowed.

    .DESCRIPTION
        Users should not be allowed to consent to applications.
        CIS Microsoft 365 Foundations Benchmark v7.0.0 (5.1.5.1, L2)

        The check fails when any ManagePermissionGrantsForSelf policy is assigned. Every one of them lets users consent
        for themselves, including microsoft-user-default-recommended ("Let Microsoft manage your consent settings").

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

    Write-Verbose 'Getting settings...'
    $settings = (Invoke-MtGraphRequest -RelativeUri "policies/authorizationPolicy").defaultUserRolePermissions

    Write-Verbose 'Executing checks'
    # Only "Do not allow user consent" leaves no ManagePermissionGrantsForSelf policy assigned. The others, including
    # microsoft-user-default-recommended, still let users consent. ManagePermissionGrantsForOwnedResource policies
    # govern what owners can consent to for their own resources, not user consent, so they are left out.
    $selfConsentPolicies = @($settings.permissionGrantPoliciesAssigned | Where-Object { "$_" -like 'ManagePermissionGrantsForSelf.*' } |
            ForEach-Object { "$_".Substring('ManagePermissionGrantsForSelf.'.Length) })
    $testResult = $selfConsentPolicies.Count -eq 0

    if ($testResult) {
        $testResultMarkdown = "Well done. Your tenant settings comply with CIS recommendations.`n`n%TestResult%"
    }
    else {
        $testResultMarkdown = "Your tenant settings do not comply with CIS recommendations.`n`n%TestResult%"
    }

    $resultMd = "| Setting | Result |`n"
    $resultMd += "| --- | --- |`n"

    if ($testResult) {
        $checkResult = '✅ Pass'
    }
    else {
        $checkResult = '❌ Fail'
    }

    $resultMd += "| User consent for applications | $checkResult |`n"
    if (-not $testResult) {
        $resultMd += "| User consent policies assigned | $(($selfConsentPolicies | ForEach-Object { Get-MtSafeMarkdown -Text $_ }) -join ', ') |`n"
    }

    $testResultMarkdown = $testResultMarkdown -replace '%TestResult%', $resultMd

    Add-MtTestResultDetail -Result $testResultMarkdown
    return $testResult
}
