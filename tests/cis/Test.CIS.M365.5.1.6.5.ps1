function Test-MtCisCrossTenantCollaborationOutboundLimited {
    <#
    .SYNOPSIS
        Checks that the default cross-tenant access settings limit outbound B2B collaboration.

    .DESCRIPTION
        Reads the default cross-tenant access policy (policies/crossTenantAccessPolicy/default). Outbound B2B
        collaboration passes in one of two states: Rights Management only (users and groups allowed, applications
        allowed with exactly one target, Microsoft Rights Management Services 00000012-0000-0000-c000-000000000000), or
        all blocked (users and groups blocked for AllUsers, applications blocked for AllApplications). Organisations
        allow collaboration with specific partners in organisational settings, which this test does not evaluate.
        CIS Microsoft 365 Foundations Benchmark v8.0.0 (5.1.6.5, L2)

    .EXAMPLE
        Test-MtCisCrossTenantCollaborationOutboundLimited

        Returns true if the default settings limit outbound B2B collaboration.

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
        Author = 'royklo'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    Write-Verbose 'Getting the default cross-tenant access policy...'
    $policy = Invoke-MtGraphRequest -RelativeUri 'policies/crossTenantAccessPolicy/default'
    $rightsManagementServiceId = '00000012-0000-0000-c000-000000000000'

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

    $outbound = $policy.b2bCollaborationOutbound
    $appTargets = @($outbound.applications.targets | ForEach-Object { $_.target } | Where-Object { $_ })
    $rightsManagementOnly = $outbound.usersAndGroups.accessType -eq 'allowed' -and $outbound.applications.accessType -eq 'allowed' -and
        $appTargets.Count -eq 1 -and $appTargets[0] -eq $rightsManagementServiceId
    $allBlocked = (& $blocksAll $outbound.usersAndGroups 'AllUsers') -and (& $blocksAll $outbound.applications 'AllApplications')
    $testResult = [bool]($rightsManagementOnly -or $allBlocked)

    $state = if ($rightsManagementOnly) { 'Rights Management only' } elseif ($allBlocked) { 'All blocked' } else { 'Not limited' }
    $testResultMarkdown = if ($testResult) {
        "Well done. The default cross-tenant access settings limit outbound B2B collaboration ($state).`n`n"
    } else {
        "The default cross-tenant access settings do not limit outbound B2B collaboration. Allow only Microsoft Rights Management Services, or block all users and applications.`n`n"
    }
    $testResultMarkdown += "| Setting | Value |`n"
    $testResultMarkdown += "| --- | --- |`n"
    $testResultMarkdown += "| Outbound B2B collaboration: users and groups | $(& $describe $outbound.usersAndGroups) |`n"
    $testResultMarkdown += "| Outbound B2B collaboration: applications | $(& $describe $outbound.applications) |`n"
    $testResultMarkdown += "| Result | $state $(if ($testResult) { '✅ Pass' } else { '❌ Fail' }) |`n"

    Add-MtTestResultDetail -Result $testResultMarkdown
    return $testResult
}
