function Test-MtCisaAppUserConsent {
    <#
    .SYNOPSIS
    Checks if user app consent is prevented

    .DESCRIPTION
    Only administrators SHALL be allowed to consent to applications.

    .EXAMPLE
    Test-MtCisaAppUserConsent

    Returns true if disabled

    .LINK
    https://maester.dev/docs/commands/Test-MtCisaAppUserConsent
    #>
    [MaesterTest(
        Id = 'CISA.MS.AAD.5.2',
        Title = 'Only administrators SHALL be allowed to consent to applications.',
        Product = 'entra',
        Feature = 'app-consent',
        Area = 'applications',
        ResourceType = 'Tenant',
        Severity = 'High',
        UserImpact = 'Medium',
        ImplementationCost = 'Low',
        Mitre = ('T1098.001', 'T1098.003', 'T1528', 'T1566.002'),
        Control = 'cisa-scuba:MS.AAD.5.2',
        Service = 'Graph',
        Author = 'soulemike',
        Contributor = 'merill'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $result = Invoke-MtGraphRequest -RelativeUri "policies/authorizationPolicy" -ApiVersion v1.0

    # Only "Do not allow user consent" leaves no ManagePermissionGrantsForSelf policy assigned. The others, including
    # microsoft-user-default-recommended, still let users consent. ManagePermissionGrantsForOwnedResource policies
    # govern what owners can consent to for their own resources, not user consent, so they are left out.
    $permissions = @($result.defaultUserRolePermissions.permissionGrantPoliciesAssigned | Where-Object {
            "$_" -like "ManagePermissionGrantsForSelf.*" })

    $testResult = $permissions.Count -eq 0

    if ($testResult) {
        $testResultMarkdown = "Well done. **[User consent for applications](https://entra.microsoft.com/#view/Microsoft_AAD_IAM/ConsentPoliciesMenuBlade/~/UserSettings)** is set to **Do not allow user consent** in your tenant."
    } else {
        $policyNames = @($permissions | ForEach-Object { Get-MtSafeMarkdown -Text ("$_".Substring('ManagePermissionGrantsForSelf.'.Length)) }) -join ', '
        $testResultMarkdown = "Your tenant [allows users to consent for applications](https://entra.microsoft.com/#view/Microsoft_AAD_IAM/ConsentPoliciesMenuBlade/~/UserSettings). The recommended setting is **Do not allow user consent**."
        $testResultMarkdown += "`n`n| Setting | Value |`n| --- | --- |`n| User consent policies assigned | $policyNames |"
    }
    Add-MtTestResultDetail -Result $testResultMarkdown
    return $testResult
}
