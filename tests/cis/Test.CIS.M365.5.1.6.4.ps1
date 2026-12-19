function Test-MtCisCrossTenantOutboundDirectConnectBlocked {
    <#
    .SYNOPSIS
        Checks that the default cross-tenant access settings block outbound B2B direct connect.

    .DESCRIPTION
        Reads the default cross-tenant access policy. Outbound B2B direct connect must be blocked for all users and
        groups (target AllUsers) and for all external applications (target AllApplications). Organizational settings,
        which allow specific partner organizations, are not evaluated.
        CIS Microsoft 365 Foundations Benchmark v8.0.0 (5.1.6.4, L1)

    .EXAMPLE
        Test-MtCisCrossTenantOutboundDirectConnectBlocked

        Returns true if the default settings block outbound B2B direct connect for all users and all applications.

    .LINK
        https://maester.dev/docs/tests/CIS.M365.5.1.6.4
    #>
    [MaesterTest(
        Id = 'CIS.M365.5.1.6.4',
        Title = 'Ensure default cross-tenant access settings block outbound B2B direct connect',
        Product = 'entra',
        Feature = 'external-identities',
        Area = 'external-access',
        ResourceType = 'Tenant',
        Severity = 'Medium',
        UserImpact = 'Medium',
        ImplementationCost = 'Low',
        Mitre = 'T1537',
        Control = ('cis-m365:5.1.6.4', 'nist-800-53-r5:AC-20'),
        Service = 'Graph',
        Author = 'bastienperez'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    Write-Verbose 'Getting the default cross-tenant access policy...'
    $policy = Invoke-MtGraphRequest -RelativeUri 'policies/crossTenantAccessPolicy/default'
    $outbound = $policy.b2bDirectConnectOutbound

    $usersAccess = [string]$outbound.usersAndGroups.accessType
    $usersTargets = @($outbound.usersAndGroups.targets | ForEach-Object { [string]$_.target } | Where-Object { $_ })
    $appsAccess = [string]$outbound.applications.accessType
    $appsTargets = @($outbound.applications.targets | ForEach-Object { [string]$_.target } | Where-Object { $_ })

    $rows = @(
        [pscustomobject]@{
            Setting = 'Users and groups'
            Access  = $usersAccess
            Targets = $usersTargets
            Pass    = $usersAccess -eq 'blocked' -and $usersTargets -contains 'AllUsers'
        }
        [pscustomobject]@{
            Setting = 'External applications'
            Access  = $appsAccess
            Targets = $appsTargets
            Pass    = $appsAccess -eq 'blocked' -and $appsTargets -contains 'AllApplications'
        }
    )
    $testResult = @($rows | Where-Object { -not $_.Pass }).Count -eq 0

    $resultMd = "| Outbound B2B direct connect | Access | Applies to | Result |`n"
    $resultMd += "| --- | --- | --- | --- |`n"
    foreach ($row in $rows) {
        $access = if ($row.Access) { Get-MtSafeMarkdown -Text $row.Access } else { 'Not set' }
        $targets = if ($row.Targets.Count -gt 0) { Get-MtSafeMarkdown -Text ($row.Targets -join ', ') } else { 'None' }
        $resultMd += "| $($row.Setting) | $access | $targets | $(if ($row.Pass) { '✅ Pass' } else { '❌ Fail' }) |`n"
    }

    if ($testResult) {
        $testResultMarkdown = "Well done. The default cross-tenant access settings block outbound B2B direct connect for all users and all external applications.`n`n%TestResult%"
    } else {
        $testResultMarkdown = "The default cross-tenant access settings do not block outbound B2B direct connect for all users and all external applications.`n`n%TestResult%"
    }
    $testResultMarkdown = $testResultMarkdown.Replace('%TestResult%', $resultMd)

    Add-MtTestResultDetail -Result $testResultMarkdown
    return $testResult
}
