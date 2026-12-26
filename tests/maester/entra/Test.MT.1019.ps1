function Test-MtCaApplicationEnforcedRestriction {
    <#
    .Synopsis
    Checks if the tenant has at least one Conditional Access policy configured to enable application-enforced restrictions.

    .Description
    A Conditional Access policy with application-enforced restrictions can help minimize the risk of data leakage from a shared device.

    Learn more:
    https://aka.ms/CATemplatesAppRestrictions

    .Example
    Test-MtCaApplicationEnforcedRestriction

    .LINK
    https://maester.dev/docs/commands/Test-MtCaApplicationEnforcedRestriction
    #>
    [MaesterTest(
        Id = 'MT.1019',
        Title = 'At least one Conditional Access policy is configured to enable application enforced restrictions.',
        Product = 'entra',
        RelatedProduct = ('sharepoint', 'exchange'),
        Feature = 'conditional-access',
        Area = 'access-control',
        ResourceType = 'Tenant',
        Severity = 'Medium',
        UserImpact = 'Medium',
        ImplementationCost = 'Medium',
        Mitre = ('T1213.002', 'T1530'),
        Service = 'Graph',
        License = 'AAD_PREMIUM',
        Author = 'f-bader',
        Contributor = 'thomas-s-schmidt'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        # Pass when an enabled Conditional Access baseline policy already requires a compliant device for all users and Office 365 / All apps.
        [bool] $AcceptCompliantDeviceBaseline = $false
    )

    $policies = Get-MtConditionalAccessPolicy | Where-Object { $_.state -eq 'enabled' }

    $testDescription = '
Microsoft recommends blocking or limiting access to SharePoint, OneDrive, and Exchange content from unmanaged devices.

See [Use application enforced restrictions for unmanaged devices - Microsoft Learn](https://aka.ms/CATemplatesAppRestrictions)'
    $testResult = "These Conditional Access policies enforce restrictions for unmanaged devices:`n`n%TestResult%"

    $matchingPolicies = [System.Collections.Generic.List[object]]::new()
    $baselinePolicies = [System.Collections.Generic.List[object]]::new()
    $result = $false
    foreach ($policy in $policies) {
        $includeUsers = @($policy.conditions.users.includeUsers)
        $clientAppTypes = @($policy.conditions.clientAppTypes)
        $includeApps = @($policy.conditions.applications.includeApplications)
        $excludeApps = @($policy.conditions.applications.excludeApplications)

        if ( 'All' -in $includeUsers `
                -and 'all' -in $clientAppTypes `
                -and $policy.sessionControls.applicationEnforcedRestrictions.isEnabled -eq $true `
                -and 'Office365' -in $includeApps `
        ) {
            $result = $true
            $CurrentResult = $true
            $matchingPolicies.Add($policy)
        } else {
            $CurrentResult = $false

            # Detect a baseline policy that already requires a compliant device across all users, Office 365 / All apps,
            # all client app types, all platforms, and without risk/location/device-filter scoping.
            $coversApps = ('All' -in $includeApps -or 'Office365' -in $includeApps) -and ('Office365' -notin $excludeApps)
            $coversClientApps = ('all' -in $clientAppTypes) -or ('browser' -in $clientAppTypes -and 'mobileAppsAndDesktopClients' -in $clientAppTypes)

            $platforms = $policy.conditions.platforms
            $coversAllPlatforms = $true
            if ($platforms) {
                $incPlatforms = @($platforms.includePlatforms | Where-Object { $_ })
                $excPlatforms = @($platforms.excludePlatforms | Where-Object { $_ })
                if (($incPlatforms.Count -gt 0 -and 'all' -notin $incPlatforms) -or $excPlatforms.Count -gt 0) {
                    $coversAllPlatforms = $false
                }
            }

            $locations = $policy.conditions.locations
            $coversAllLocations = $true
            if ($locations) {
                $incLocations = @($locations.includeLocations | Where-Object { $_ })
                $excLocations = @($locations.excludeLocations | Where-Object { $_ })
                if (($incLocations.Count -gt 0 -and 'All' -notin $incLocations) -or $excLocations.Count -gt 0) {
                    $coversAllLocations = $false
                }
            }

            $hasDeviceFilter = [bool]($policy.conditions.devices -and $policy.conditions.devices.deviceFilter -and -not [string]::IsNullOrWhiteSpace([string]$policy.conditions.devices.deviceFilter.rule))
            $hasRiskCondition = @($policy.conditions.signInRiskLevels | Where-Object { $_ }).Count -gt 0 -or
                @($policy.conditions.userRiskLevels | Where-Object { $_ }).Count -gt 0 -or
                @($policy.conditions.insiderRiskLevels | Where-Object { $_ }).Count -gt 0

            $grant = $policy.grantControls
            $builtInControls = if ($grant) { @($grant.builtInControls | Where-Object { $_ }) } else { @() }
            $hasExtraOrGrant = [bool]($grant -and (
                    @($grant.customAuthenticationFactors | Where-Object { $_ }).Count -gt 0 -or
                    @($grant.termsOfUse | Where-Object { $_ }).Count -gt 0 -or
                    $null -ne $grant.authenticationStrength
                ))
            $requiresCompliantDevice = 'compliantDevice' -in $builtInControls -and (
                ($grant.operator -eq 'AND') -or
                ($builtInControls.Count -eq 1 -and -not $hasExtraOrGrant)
            )

            if ('All' -in $includeUsers -and $coversApps -and $coversClientApps -and $coversAllPlatforms -and $coversAllLocations -and -not $hasDeviceFilter -and -not $hasRiskCondition -and $requiresCompliantDevice) {
                $baselinePolicies.Add($policy)
            }
        }
        Write-Verbose "$($policy.displayName) - $CurrentResult"
    }

    $reportedPolicies = $matchingPolicies
    if ($result -eq $false) {
        if ($baselinePolicies.Count -gt 0 -and $AcceptCompliantDeviceBaseline) {
            $result = $true
            $reportedPolicies = $baselinePolicies
            $testResult = "No Conditional Access policy enables application-enforced restrictions, but ``AcceptCompliantDeviceBaseline`` is enabled and these baseline policies already require a compliant device:`n`n%TestResult%"
        } elseif ($baselinePolicies.Count -gt 0) {
            $reportedPolicies = $baselinePolicies
            $testResult = "There was no Conditional Access policy enforcing restrictions for unmanaged devices. The following enabled baseline policy(ies) already require a compliant device; set ``AcceptCompliantDeviceBaseline`` to ``true`` in ``TestSettings`` for ``MT.1019`` if you want this check to pass on that baseline:`n`n%TestResult%"
        } else {
            $testResult = 'There was no Conditional Access policy enforcing restrictions for unmanaged devices.'
        }
    }

    Add-MtTestResultDetail -Description $testDescription -Result $testResult -GraphObjects $reportedPolicies.ToArray() -GraphObjectType ConditionalAccess
    return $result
}
