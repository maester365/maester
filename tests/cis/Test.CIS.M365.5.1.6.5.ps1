function Test-MtCisCrossTenantOutboundCollaborationLimited {
    <#
    .SYNOPSIS
        Checks that the default cross-tenant access settings limit outbound B2B collaboration.

    .DESCRIPTION
        Reads the default cross-tenant access policy. Outbound B2B collaboration must be limited in one of two ways:
        allowed only to the Microsoft Rights Management Services application (the only application target), or
        blocked for all users and groups (target AllUsers) and all external applications (target AllApplications).
        Organizational settings, which allow specific partner organizations, are not evaluated.
        CIS Microsoft 365 Foundations Benchmark v8.0.0 (5.1.6.5, L2)

    .EXAMPLE
        Test-MtCisCrossTenantOutboundCollaborationLimited

        Returns true if the default settings allow outbound B2B collaboration only to Microsoft Rights Management
        Services, or block it for all users and all applications.

    .LINK
        https://maester.dev/docs/tests/CIS.M365.5.1.6.5
    #>
    [MaesterTest(
        Id = 'CIS.M365.5.1.6.5',
        Title = 'Ensure default cross-tenant access settings limit outbound B2B collaboration',
        Product = 'entra',
        Feature = 'external-identities',
        Area = 'external-access',
        ResourceType = 'Tenant',
        Severity = 'Medium',
        UserImpact = 'Medium',
        ImplementationCost = 'Medium',
        Mitre = 'T1537',
        Control = ('cis-m365:5.1.6.5', 'nist-800-53-r5:AC-20'),
        Service = 'Graph',
        Author = 'bastienperez'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    # Microsoft Rights Management Services, the application users sign in to when they open content another
    # organization encrypted with Microsoft Purview.
    $rightsManagementAppId = '00000012-0000-0000-c000-000000000000'

    Write-Verbose 'Getting the default cross-tenant access policy...'
    $policy = Invoke-MtGraphRequest -RelativeUri 'policies/crossTenantAccessPolicy/default'
    $outbound = $policy.b2bCollaborationOutbound

    $usersAccess = [string]$outbound.usersAndGroups.accessType
    $usersTargets = @($outbound.usersAndGroups.targets | ForEach-Object { [string]$_.target } | Where-Object { $_ })
    $appsAccess = [string]$outbound.applications.accessType
    $appsTargets = @($outbound.applications.targets | ForEach-Object { [string]$_.target } | Where-Object { $_ })

    $rightsManagementOnly = $usersAccess -eq 'allowed' -and $appsAccess -eq 'allowed' -and
        $appsTargets.Count -eq 1 -and $appsTargets[0] -eq $rightsManagementAppId
    $allBlocked = $usersAccess -eq 'blocked' -and $usersTargets -contains 'AllUsers' -and
        $appsAccess -eq 'blocked' -and $appsTargets -contains 'AllApplications'
    $testResult = $rightsManagementOnly -or $allBlocked

    $configuration = if ($rightsManagementOnly) {
        'Rights Management only'
    } elseif ($allBlocked) {
        'All blocked'
    } else {
        'Not limited'
    }

    $resultMd = "| Outbound B2B collaboration | Access | Applies to |`n"
    $resultMd += "| --- | --- | --- |`n"
    foreach ($row in @(
            @{ Setting = 'Users and groups'; Access = $usersAccess; Targets = $usersTargets }
            @{ Setting = 'External applications'; Access = $appsAccess; Targets = $appsTargets }
        )) {
        $access = if ($row.Access) { Get-MtSafeMarkdown -Text $row.Access } else { 'Not set' }
        $targets = @($row.Targets | ForEach-Object { if ($_ -eq $rightsManagementAppId) { "Microsoft Rights Management Services ($_)" } else { $_ } })
        $targetsText = if ($targets.Count -gt 0) { Get-MtSafeMarkdown -Text ($targets -join ', ') } else { 'None' }
        $resultMd += "| $($row.Setting) | $access | $targetsText |`n"
    }
    $resultMd += "`nConfiguration: **$configuration** $(if ($testResult) { '✅ Pass' } else { '❌ Fail' })`n"

    if ($testResult) {
        $testResultMarkdown = "Well done. The default cross-tenant access settings limit outbound B2B collaboration.`n`n%TestResult%"
    } else {
        $testResultMarkdown = "The default cross-tenant access settings do not limit outbound B2B collaboration. Allow only Microsoft Rights Management Services, or block all users and all external applications.`n`n%TestResult%"
    }
    $testResultMarkdown = $testResultMarkdown.Replace('%TestResult%', $resultMd)

    Add-MtTestResultDetail -Result $testResultMarkdown
    return $testResult
}
