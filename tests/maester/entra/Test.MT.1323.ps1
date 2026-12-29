function Test-MtCaUnregisteredDeviceFilter {
    <#
    .SYNOPSIS
    Device filters should not let unregistered devices skip Conditional Access policies.

    .DESCRIPTION
    Checks device exclusions on enabled policies and plan rules. Looks for another policy that protects
    the same users and resources when a device is unregistered.

    .EXAMPLE
    Invoke-MtTest -Id MT.1323

    .LINK
    https://maester.dev/docs/tests/MT.1323
    #>
    [MaesterTest(
        Id                 = 'MT.1323',
        Title              = 'Device filters should not let unregistered devices skip Conditional Access policies.',
        Product            = 'entra',
        Feature            = 'conditional-access',
        Area               = 'access-control',
        ResourceType       = 'ConditionalAccessPolicy',
        Severity           = 'High',
        UserImpact         = 'Medium',
        ImplementationCost = 'Medium',
        Mitre              = 'T1078.004',
        Service            = 'Graph',
        License            = 'AAD_PREMIUM',
        Author             = 'julien-ly'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Object IDs of emergency access accounts and groups.
        [MaesterParameter(Setting = 'EmergencyAccessAccounts')]
        [object[]] $EmergencyAccessAccounts = @()
    )

    try {
        $policies = @(Get-MtConditionalAccessPolicy -ErrorAction Stop)
    } catch {
        if ($_.Exception.Response.StatusCode -notin 401, 403) { throw }
        Add-MtTestResultDetail -SkippedBecause NotAuthorized
        return $null
    }

    $fallbacks = [System.Collections.Generic.List[object]]::new()
    $gaps = [System.Collections.Generic.List[object]]::new()
    $details = [System.Collections.Generic.List[string]]::new()
    $failed = $review = $false
    foreach ($policy in $policies) {
        if ($policy.state -notin 'enabled', 'disabled', 'enabledForReportingButNotEnforced') { throw 'Invalid Conditional Access policy state.' }
        $c = $policy.conditions
        if ($policy.state -ne 'enabled' -or 'None' -in $c.users.includeUsers -or 'None' -in $c.applications.includeApplications) { continue }
        if (!$c -or !$policy.displayName) { throw 'Missing Conditional Access policy conditions or name.' }
        $filter = $c.devices.deviceFilter
        $grant = $policy.grantControls
        $controls = @($grant.builtInControls | Where-Object { $_ })
        if ($grant.authenticationStrength) { $controls += 'authentication strength' }
        if ($grant.termsOfUse) { $controls += 'terms of use' }
        if ($grant.customAuthenticationFactors) { $controls += 'custom control' }
        $name = Get-MtSafeMarkdown $policy.displayName
        $requires = if ($controls) { Get-MtSafeMarkdown ($controls -join " $($grant.operator) ") } else { 'session controls only' }
        if ($null -ne $filter) {
            $matchesDevice = Get-MtUnregisteredDeviceFilterResult -Rule $filter.rule
            $rule = if ([string]::IsNullOrWhiteSpace($filter.rule)) { '(empty rule)' } else { Get-MtSafeMarkdown $filter.rule }
            $description = "**$name** ($requires), filter $rule"
            if ($null -eq $matchesDevice -or $filter.mode -notin 'include', 'exclude') {
                $details.Add("$description — check the filter. Maester could not evaluate it.")
                $review = $true
                continue
            }
            if ($filter.mode -eq 'exclude' -and $matchesDevice) {
                if ($controls) {
                    $gaps.Add(@{ Conditions = $c; Description = $description })
                } else {
                    $details.Add("$description — review the session controls that unregistered devices skip.")
                    $review = $true
                }
                continue
            }
            if ($filter.mode -eq 'include' -and !$matchesDevice) { continue }
        }

        # A weaker alternative in an OR grant or another sign-in condition can leave devices unprotected.
        $protects = @($controls | Where-Object { $_ -in 'block', 'mfa', 'authentication strength', 'compliantDevice', 'domainJoinedDevice' })
        if (!$protects -or ($grant.operator -ne 'AND' -and $protects.Count -ne $controls.Count)) { continue }
        if (($c.clientAppTypes -and 'all' -notin $c.clientAppTypes) -or $c.signInRiskLevels -or $c.userRiskLevels -or
            ($c.platforms.includePlatforms -and 'all' -notin $c.platforms.includePlatforms) -or $c.platforms.excludePlatforms -or
            ($c.locations.includeLocations -and 'all' -notin $c.locations.includeLocations) -or $c.locations.excludeLocations -or
            $c.authenticationFlows.transferMethods -or $c.insiderRiskLevels -or $c.applications.applicationFilter) { continue }
        $fallbacks.Add(@{ Conditions = $c; Description = "**$name** ($requires)" })
    }

    $emergency = @{
        Users = @($EmergencyAccessAccounts | Where-Object { !$_.Type -or $_.Type -eq 'User' } | ForEach-Object { $_.Id })
        Groups = @($EmergencyAccessAccounts | Where-Object Type -eq 'Group' | ForEach-Object { $_.Id })
    }
    # Each selected guest type applies to the same set of external tenants.
    $coversGuests = {
        param($scope, $target)
        if (!$scope -or !$target) { return $false }
        $types = $scope.guestOrExternalUserTypes -split '\s*,\s*'
        if (($target.guestOrExternalUserTypes -split '\s*,\s*') | Where-Object { $_ -notin $types }) { return $false }
        if (!$scope.externalTenants -or $scope.externalTenants.membershipKind -eq 'all') { return $true }
        if ($target.externalTenants.membershipKind -ne 'enumerated') { return $false }
        return !($target.externalTenants.members | Where-Object { $_ -notin $scope.externalTenants.members })
    }
    # The same two Office 365 services recognized by MT.1019.
    $officeApps = '00000002-0000-0ff1-ce00-000000000000', '00000003-0000-0ff1-ce00-000000000000'
    foreach ($gap in $gaps) {
        $source = $gap.Conditions
        $cover = $partial = $null
        $guests = $source.users.includeGuestsOrExternalUsers
        $userTargets = @($source.users.includeUsers) + @($source.users.includeGroups) + @($source.users.includeRoles)
        $apps = $source.applications.includeApplications
        :candidate foreach ($fallback in $fallbacks) {
            $other = $fallback.Conditions
            $extra = [System.Collections.Generic.List[string]]::new()
            $excluded = @($other.users.excludeUsers) + @($other.users.excludeGroups) + @($other.users.excludeRoles)
            $excludedGuests = $other.users.excludeGuestsOrExternalUsers
            if (!($userTargets | Where-Object { $_ -and $_ -notin $excluded }) -and (!$guests -or (& $coversGuests $excludedGuests $guests))) { continue }
            if ($guests -and 'All' -notin $other.users.includeUsers -and !(& $coversGuests $other.users.includeGuestsOrExternalUsers $guests)) { continue }
            if ($excludedGuests -and !(& $coversGuests $source.users.excludeGuestsOrExternalUsers $excludedGuests)) {
                $extra.Add("guests $(Get-MtSafeMarkdown $excludedGuests.guestOrExternalUserTypes)")
            }
            $excludedApps = @($other.applications.excludeApplications)
            if ('Office365' -in $excludedApps) { $excludedApps += $officeApps }
            if ($apps -and !($apps | Where-Object { $_ -notin $excludedApps })) { continue }
            # Compare explicit assignments by kind. All users includes groups and roles, not vice versa.
            foreach ($kind in 'Users', 'Groups', 'Roles', 'Applications') {
                $field = if ($kind -eq 'Applications') { 'applications' } else { 'users' }
                $all = if ($field -eq 'users') { 'includeUsers' } else { 'includeApplications' }
                $from, $to = $source.$field, $other.$field
                foreach ($id in $from."include$kind") {
                    if ($kind -eq 'Applications' -and 'Office365' -in $to.$all -and $id -in $officeApps) { continue }
                    if ('All' -notin $to.$all -and $id -notin $to."include$kind") { continue candidate }
                }
                foreach ($id in $to."exclude$kind") {
                    if ($id -notin $from."exclude$kind" -and $id -notin $emergency[$kind]) { $extra.Add("$kind $(Get-MtSafeMarkdown $id)") }
                }
            }
            foreach ($target in 'includeUserActions', 'includeAuthenticationContextClassReferences') {
                if ($source.applications.$target | Where-Object { $_ -notin $other.applications.$target }) { continue candidate }
            }
            if ($extra.Count) {
                $partial = "$($fallback.Description) also excludes $($extra -join ', ')."
                continue
            }
            $cover = $fallback.Description
            break
        }
        if ($cover) {
            $details.Add("$($gap.Description) — $cover still applies to unregistered devices.")
        } elseif ($partial) {
            $details.Add("$($gap.Description) — $partial")
            $review = $true
        } else {
            $details.Add("$($gap.Description) — no other policy covers the same users and resources on unregistered devices.")
            $failed = $true
        }
    }

    $list = if ($details.Count) { "`n`n- " + ($details -join "`n- ") }
    if ((Get-MtSession).CaPlanReadWarning) {
        Add-MtTestResultDetail -Result ("Policy plans could not be verified. Only standalone policies are shown." + $list) -Investigate
        return $null
    }
    if ($failed) {
        Add-MtTestResultDetail -Result ("Unregistered devices can skip a Conditional Access requirement." + $list)
        return $false
    }
    if ($review) {
        Add-MtTestResultDetail -Result ("Review these device filters and policy exclusions." + $list) -Investigate
        return $null
    }
    Add-MtTestResultDetail -Result ("Well done. No device exclusion leaves an uncovered grant requirement for unregistered devices." + $list)
    return $true
}
