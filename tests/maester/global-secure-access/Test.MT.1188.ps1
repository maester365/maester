function Test-MtGsaPrivateAccessAppCompliantDevice {
    <#
    .SYNOPSIS
        Checks if all Entra Private Access applications are covered by a Conditional Access policy that requires a managed device.

    .DESCRIPTION
        Every Entra Private Access (and Quick Access) application should be protected by an enabled
        Conditional Access policy that requires a managed device - either by targeting the
        application directly or via All cloud apps. A policy must require
        'compliantDevice' (Intune compliant) or 'domainJoinedDevice' (Microsoft Entra hybrid joined),
        with no alternative that allows an unmanaged device.

        Note: this check evaluates application coverage only. It does not evaluate whether the policy
        applies to every user of the app (a policy could be scoped to a subset of users).

    .EXAMPLE
        Test-MtGsaPrivateAccessAppCompliantDevice

        Returns $true if every Entra Private Access application is covered by a managed-device policy.

    .LINK
        https://maester.dev/docs/commands/Test-MtGsaPrivateAccessAppCompliantDevice
    #>
    [MaesterTest(
        Id = 'MT.1188',
        Title = 'Entra Private Access applications should be covered by a Conditional Access policy that requires a managed device.',
        Product = 'entra',
        Feature = 'global-secure-access',
        Area = 'access-control',
        ResourceType = 'ServicePrincipal',
        Severity = 'Medium',
        UserImpact = 'Medium',
        ImplementationCost = 'Medium',
        Mitre = ('T1078.004', 'T1133'),
        Control = ('nist-800-53-r5:AC-17', 'nist-800-53-r5:IA-3'),
        Service = 'Graph',
        License = 'AAD_PREMIUM',
        Lifecycle = 'Preview',
        Author = 'crmhh'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param ()

    Write-Verbose "Running Test-MtGsaPrivateAccessAppCompliantDevice..."

    $apps = Get-MtPrivateAccessApplication
    if (-not $apps) {
        Add-MtTestResultDetail -Result 'No Entra Private Access applications were found in this tenant.'
        return $null
    }

    # A policy only *requires* a managed device when a managed-device control is on every satisfiable
    # grant path. With operator 'AND' a present managed-device control is always required; with 'OR'
    # any single control satisfies the grant, so managed device is only guaranteed when every control
    # is a managed-device control (no bypass such as 'mfa').
    $managedDeviceControls = @('compliantDevice', 'domainJoinedDevice')
    $compliancePolicies = Get-MtConditionalAccessPolicy | Where-Object {
        $controls = @($_.grantControls.builtInControls)
        $hasManagedDevice  = @($controls | Where-Object { $_ -in $managedDeviceControls }).Count -gt 0
        $onlyManagedDevice = ($controls.Count -gt 0) -and
            (@($controls | Where-Object { $_ -notin $managedDeviceControls }).Count -eq 0) -and
            -not (Test-MtCaAdditionalOrGrant -GrantControls $_.grantControls)
        $_.state -eq 'enabled' -and $hasManagedDevice -and (
            ($_.grantControls.operator -eq 'AND') -or $onlyManagedDevice
        )
    }

    $coverage = @()
    foreach ($app in $apps) {
        $coveringPolicy = $null
        foreach ($policy in $compliancePolicies) {
            $includeApplications = @($policy.conditions.applications.includeApplications)
            $excludeApplications = @($policy.conditions.applications.excludeApplications)
            if (($includeApplications -contains 'All' -or $includeApplications -contains $app.appId) -and ($excludeApplications -notcontains $app.appId)) {
                # Note whether coverage comes from an app-specific target or a broad 'All cloud apps' policy,
                # so a surprising pass (app excluded from one policy but still swept in by a broad one) is visible.
                $scope = if ($includeApplications -contains $app.appId) { 'app-specific' } else { 'All cloud apps' }
                $coveringPolicy = "$($policy.displayName) ($scope)"
                break
            }
        }
        $coverage += [pscustomobject]@{ App = $app.displayName; CoveredBy = $coveringPolicy }
    }

    $uncovered = @($coverage | Where-Object { -not $_.CoveredBy })
    $result = ($uncovered.Count -eq 0)
    if ($result) {
        $testResult = "Well done. All Entra Private Access applications are covered by a Conditional Access policy that requires a managed device.`n`n"
        $testResult += "| Application | Covered by |`n| --- | --- |`n"
        foreach ($entry in $coverage) {
            $testResult += "| $($entry.App) | $($entry.CoveredBy) |`n"
        }
    } else {
        $testResult = "These Entra Private Access applications are **not** covered by any enabled managed-device Conditional Access policy:`n`n"
        foreach ($entry in $uncovered) {
            $testResult += "* $($entry.App)`n"
        }
    }

    Add-MtTestResultDetail -Result $testResult
    return $result
}
