function Test-MtCisCrossTenantDirectConnectOutboundBlocked {
    <#
    .SYNOPSIS
        Checks that the default cross-tenant access settings block outbound B2B direct connect.

    .DESCRIPTION
        Reads the default cross-tenant access policy (policies/crossTenantAccessPolicy/default). Outbound B2B direct
        connect must be blocked for all users and groups (accessType blocked, target AllUsers) and for all applications
        (accessType blocked, target AllApplications). Organisations that need direct connect allow it per partner in
        organisational settings, which this test does not evaluate.
        CIS Microsoft 365 Foundations Benchmark v8.0.0 (5.1.6.4, L1)

    .EXAMPLE
        Test-MtCisCrossTenantDirectConnectOutboundBlocked

        Returns true if the default settings block outbound B2B direct connect.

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
        UserImpact = 'Low',
        ImplementationCost = 'Low',
        Mitre = 'T1537',
        Control = ('cis-m365:5.1.6.4', 'nist-800-53-r5:AC-20'),
        Service = 'Graph',
        Author = 'royklo'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    Write-Verbose 'Getting the default cross-tenant access policy...'
    $policy = Invoke-MtGraphRequest -RelativeUri 'policies/crossTenantAccessPolicy/default'

    # A setting blocks everything when its accessType is blocked and its targets include the catch-all target.
    $describe = {
        param($Setting)
        $targets = @($Setting.targets | ForEach-Object { $_.target } | Where-Object { $_ })
        "$($Setting.accessType) ($(if ($targets.Count -gt 0) { $targets -join ', ' } else { 'no targets' }))"
    }
    $blocksAll = {
        param($Setting, $AllTarget)
        $Setting.accessType -eq 'blocked' -and @($Setting.targets | Where-Object { $_.target -eq $AllTarget }).Count -gt 0
    }

    $outbound = $policy.b2bDirectConnectOutbound
    $usersBlocked = & $blocksAll $outbound.usersAndGroups 'AllUsers'
    $appsBlocked = & $blocksAll $outbound.applications 'AllApplications'
    $testResult = [bool]($usersBlocked -and $appsBlocked)

    $testResultMarkdown = if ($testResult) {
        "Well done. The default cross-tenant access settings block outbound B2B direct connect for all users and all applications.`n`n"
    } else {
        "The default cross-tenant access settings do not block outbound B2B direct connect for all users and all applications.`n`n"
    }
    $testResultMarkdown += "| Setting | Value | Result |`n"
    $testResultMarkdown += "| --- | --- | --- |`n"
    $testResultMarkdown += "| Outbound B2B direct connect: users and groups | $(& $describe $outbound.usersAndGroups) | $(if ($usersBlocked) { '✅ Pass' } else { '❌ Fail' }) |`n"
    $testResultMarkdown += "| Outbound B2B direct connect: applications | $(& $describe $outbound.applications) | $(if ($appsBlocked) { '✅ Pass' } else { '❌ Fail' }) |`n"

    Add-MtTestResultDetail -Result $testResultMarkdown
    return $testResult
}
