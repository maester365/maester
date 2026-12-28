function Get-MtCisConditionalAccessScopeProblem {
    <#
    .SYNOPSIS
        Returns why a Conditional Access policy does not cover the users and applications that a CIS check requires.

    .DESCRIPTION
        Reads who the policy includes, which applications it targets and which conditions narrow it. User and group
        exclusions are not evaluated. Application exclusions for all-app policies are evaluated only with
        -ApplicationExclusion Fail. A narrowing condition is reported unless the check is about that condition.

    .PARAMETER Policy
        A Conditional Access policy as returned by Get-MtConditionalAccessPolicy.

    .PARAMETER Users
        AllUsers requires All in includeUsers. AssignedAdministratorRoles leaves the users to the check, which evaluates
        them with Get-MtCisAdministratorRoleCoverage. Guests leaves the users to the check too (guest and external user
        types). NotNone requires a user scope other than None.

    .PARAMETER Applications
        All, or the application IDs or user action that the check targets.

    .PARAMETER TargetedCondition
        Narrowing conditions that the check itself is about. These are not reported.

    .PARAMETER ApplicationExclusion
        Ignore (default) leaves application exclusions of an all-app policy to the check. Fail reports them, including an
        application filter in exclude mode, for the checks where CIS asks for all resources with no exclusions.

    .EXAMPLE
        Get-MtCisConditionalAccessScopeProblem -Policy $policy -Users AllUsers

        Returns reasons when the policy does not cover all users and all cloud apps.

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)]
        [object] $Policy,

        [ValidateSet('AllUsers', 'AssignedAdministratorRoles', 'Guests', 'NotNone')]
        [string] $Users = 'AllUsers',

        [string[]] $Applications = @('All'),

        [ValidateSet('Platforms', 'Locations', 'DeviceFilter', 'ClientAppTypes', 'UserRiskLevels', 'SignInRiskLevels', 'InsiderRiskLevels', 'AuthenticationFlows')]
        [string[]] $TargetedCondition = @(),

        [ValidateSet('Ignore', 'Fail')]
        [string] $ApplicationExclusion = 'Ignore'
    )

    # The two roles that Test-MtCaExclusionForDirectorySyncAccount expects a policy to exclude.
    $syncRoleIds = @('d29b2b05-8046-44ba-8758-1e26182fcf32', 'a92aed5d-d78a-4d16-b381-09adb37eb3b0')
    $problems = [System.Collections.Generic.List[string]]::new()
    $conditions = $Policy.conditions
    $userScope = $conditions.users
    $appScope = $conditions.applications

    $includedUsers = @($userScope.includeUsers | Where-Object { $_ })
    if ($Users -eq 'AllUsers') {
        if ($includedUsers -notcontains 'All') { $problems.Add('not all users are included') }
    } elseif ($Users -in 'AssignedAdministratorRoles', 'Guests') {
        # Evaluated by the check (Get-MtCisAdministratorRoleCoverage, or the guest and external user types).
    } elseif ($includedUsers.Count -eq 0 -or $includedUsers -contains 'None') {
        $problems.Add('no users are included')
    }
    foreach ($id in @($userScope.excludeRoles | Where-Object { $_ })) {
        if ($syncRoleIds -notcontains $id) { $problems.Add("excludes role $id") }
    }

    $includedApps = @($appScope.includeApplications | Where-Object { $_ })
    $includedActions = @($appScope.includeUserActions | Where-Object { $_ })
    $excludedApps = @($appScope.excludeApplications | Where-Object { $_ })
    if ($Applications -contains 'All') {
        if ($includedApps -notcontains 'All') { $problems.Add('not all cloud apps are included') }
        if ($ApplicationExclusion -eq 'Fail') {
            $excludedResources = @(Get-MtCisConditionalAccessExcludedApplication -Policy $Policy)
            if ($excludedResources.Count -gt 0) { $problems.Add("excludes applications: $($excludedResources -join ', ')") }
        }
    } else {
        $covered = @($includedApps + $includedActions)
        $notTargeted = @($Applications | Where-Object { $covered -notcontains $_ })
        if ($notTargeted.Count -gt 0) { $problems.Add("does not target $($notTargeted -join ', ')") }
        $targetExcluded = @($Applications | Where-Object { $excludedApps -contains $_ })
        if ($targetExcluded.Count -gt 0) { $problems.Add("excludes $($targetExcluded -join ', ')") }
    }

    if ('Platforms' -notin $TargetedCondition -and $conditions.platforms) {
        $includedPlatforms = @($conditions.platforms.includePlatforms | Where-Object { $_ })
        $excludedPlatforms = @($conditions.platforms.excludePlatforms | Where-Object { $_ })
        if (($includedPlatforms.Count -gt 0 -and $includedPlatforms -notcontains 'all') -or $excludedPlatforms.Count -gt 0) {
            $problems.Add('platforms are limited')
        }
    }
    if ('Locations' -notin $TargetedCondition -and $conditions.locations) {
        $includedLocations = @($conditions.locations.includeLocations | Where-Object { $_ })
        $excludedLocations = @($conditions.locations.excludeLocations | Where-Object { $_ })
        if (($includedLocations.Count -gt 0 -and $includedLocations -notcontains 'All') -or $excludedLocations.Count -gt 0) {
            $problems.Add('locations are limited')
        }
    }
    if ('DeviceFilter' -notin $TargetedCondition -and $conditions.devices.deviceFilter.rule) {
        $problems.Add('a device filter applies')
    }
    if ('ClientAppTypes' -notin $TargetedCondition) {
        $clientAppTypes = @($conditions.clientAppTypes | Where-Object { $_ })
        if ($clientAppTypes.Count -gt 0 -and $clientAppTypes -notcontains 'all') { $problems.Add('client app types are limited') }
    }
    if ('UserRiskLevels' -notin $TargetedCondition -and @($conditions.userRiskLevels | Where-Object { $_ }).Count -gt 0) {
        $problems.Add('a user risk condition is set')
    }
    if ('SignInRiskLevels' -notin $TargetedCondition -and @($conditions.signInRiskLevels | Where-Object { $_ }).Count -gt 0) {
        $problems.Add('a sign-in risk condition is set')
    }
    if ('InsiderRiskLevels' -notin $TargetedCondition -and @($conditions.insiderRiskLevels | Where-Object { $_ }).Count -gt 0) {
        $problems.Add('an insider risk condition is set')
    }
    if ('AuthenticationFlows' -notin $TargetedCondition -and @($conditions.authenticationFlows.transferMethods | Where-Object { $_ }).Count -gt 0) {
        $problems.Add('authentication flows are limited')
    }

    return [string[]]$problems.ToArray()
}
