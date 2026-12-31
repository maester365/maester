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
        # Emergency access accounts and groups. Excluding them from the other policy is expected.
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
    $failed = $review = $accountsUnread = $false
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
        $unread = $false
        if ($null -ne $filter) {
            $matchesDevice = Get-MtUnregisteredDeviceFilterResult -Rule $filter.rule
            $rule = if ([string]::IsNullOrWhiteSpace($filter.rule)) { '(empty rule)' } else { Get-MtSafeMarkdown $filter.rule }
            $description = "**$name** ($requires), filter $rule"
            if ($null -eq $matchesDevice -or $filter.mode -notin 'include', 'exclude') {
                $details.Add("$description. Maester could not evaluate this filter.")
                $review = $unread = $true
            } elseif ($filter.mode -eq 'exclude' -and $matchesDevice) {
                if ($controls) {
                    $gaps.Add(@{ Conditions = $c; Description = $description })
                } else {
                    $details.Add("$description. Unregistered devices skip these session controls.")
                    $review = $true
                }
                continue
            } elseif ($filter.mode -eq 'include' -and !$matchesDevice) {
                continue
            }
        }

        # A weaker alternative in an OR grant can leave devices unprotected.
        $protects = @($controls | Where-Object { $_ -in 'block', 'mfa', 'authentication strength', 'compliantDevice', 'domainJoinedDevice' })
        if (!$protects -or ($grant.operator -ne 'AND' -and $protects.Count -ne $controls.Count)) { continue }
        $fallbacks.Add(@{ Conditions = $c; Description = "**$name** ($requires)"; Unread = $unread })
    }

    # Exclusions that don't count: the two synchronization roles, as in MT.1036 and the CIS checks, and emergency access.
    $expected = @('d29b2b05-8046-44ba-8758-1e26182fcf32', 'a92aed5d-d78a-4d16-b381-09adb37eb3b0')
    if ($gaps.Count -and ($EmergencyAccessAccounts | Where-Object { $_ })) {
        try {
            $expected += @(Get-MtEmergencyAccessAccount -Account $EmergencyAccessAccounts | ForEach-Object { $_.ObjectId })
        } catch {
            $accountsUnread = $true
        }
    }
    $modern = 'browser', 'mobileAppsAndDesktopClients'
    # Compare guest types one by one. The types of a policy share the same external tenants.
    $guestTypes = {
        param($scope)
        foreach ($type in $scope.guestOrExternalUserTypes -split '\s*,\s*') {
            if ($type) { @{ Type = $type; Tenants = $scope.externalTenants } }
        }
    }
    $coversGuest = {
        param($scope, $guest)
        if ($guest.Type -notin ($scope.guestOrExternalUserTypes -split '\s*,\s*')) { return $false }
        if (!$scope.externalTenants -or $scope.externalTenants.membershipKind -eq 'all') { return $true }
        return $guest.Tenants.membershipKind -eq 'enumerated' -and !($guest.Tenants.members | Where-Object { $_ -notin $scope.externalTenants.members })
    }
    # Without a risk or flow condition, a policy applies to every sign-in.
    $coversLevels = {
        param($scope, $target)
        $levels = @($scope -split '\s*,\s*' | Where-Object { $_ })
        $needed = @($target -split '\s*,\s*' | Where-Object { $_ })
        return !$levels -or ($needed -and !($needed | Where-Object { $_ -notin $levels }))
    }
    # The same two Office 365 services recognized by MT.1019.
    $officeApps = '00000002-0000-0ff1-ce00-000000000000', '00000003-0000-0ff1-ce00-000000000000'
    $excludes = {
        param($scope, $kind)
        $ids = @($scope."exclude$kind" | Where-Object { $_ })
        if ('Office365' -in $ids) { $ids += $officeApps }
        return $ids
    }
    foreach ($gap in $gaps) {
        $source = $gap.Conditions
        $cover = $partial = $null
        $appFilter = $source.applications.applicationFilter
        # Only application IDs can be told apart. A filter or a suite can include any application.
        $namedApps = !$appFilter -and !($source.applications.includeApplications | Where-Object { !($_ -as [guid]) })
        $userTargets = foreach ($kind in 'Users', 'Groups', 'Roles') {
            $source.users."include$kind" | Where-Object { $_ -and $_ -notin $source.users."exclude$kind" }
        }
        $guests = & $guestTypes $source.users.includeGuestsOrExternalUsers |
            Where-Object { !(& $coversGuest $source.users.excludeGuestsOrExternalUsers $_) }
        :candidate foreach ($fallback in $fallbacks) {
            $other = $fallback.Conditions
            $extra = [System.Collections.Generic.List[string]]::new()
            $excluded = @($other.users.excludeUsers) + @($other.users.excludeGroups) + @($other.users.excludeRoles)
            $protectedGuests = $guests | Where-Object { !(& $coversGuest $other.users.excludeGuestsOrExternalUsers $_) }
            if (!$protectedGuests -and !($userTargets | Where-Object { $_ -notin $excluded })) { continue }
            if ('All' -notin $other.users.includeUsers -and
                ($guests | Where-Object { !(& $coversGuest $other.users.includeGuestsOrExternalUsers $_) })) { continue }
            $extraGuests = & $guestTypes $other.users.excludeGuestsOrExternalUsers |
                Where-Object { !(& $coversGuest $source.users.excludeGuestsOrExternalUsers $_) }
            if ($extraGuests) { $extra.Add("guests $(Get-MtSafeMarkdown ($extraGuests.Type -join ', '))") }
            foreach ($risk in 'signInRiskLevels', 'userRiskLevels', 'insiderRiskLevels', 'agentIdRiskLevels') {
                if (!(& $coversLevels $other.$risk $source.$risk)) { continue candidate }
            }
            if (!(& $coversLevels $other.authenticationFlows.transferMethods $source.authenticationFlows.transferMethods)) { continue }
            # An application filter is a rule, so only the same filter is known to cover the same applications.
            $otherFilter = $other.applications.applicationFilter
            if (!$otherFilter) {
                if ($appFilter.mode -eq 'include' -and 'All' -notin $other.applications.includeApplications) { continue }
            } elseif ($otherFilter.rule -cne $appFilter.rule -or $otherFilter.mode -ne $appFilter.mode) {
                if ($otherFilter.mode -ne 'exclude' -or $otherFilter.rule -ceq $appFilter.rule) { continue }
                $extra.Add('applications that match its filter')
            }
            # Compare explicit assignments by kind. All users includes groups and roles, not vice versa.
            foreach ($kind in 'Users', 'Groups', 'Roles', 'Applications', 'Platforms', 'Locations') {
                $field = if ($kind -in 'Groups', 'Roles') { 'users' } else { $kind }
                $from, $to = $source.$field, $other.$field
                $spared = @(& $excludes $from $kind)
                $leftOut = @(& $excludes $to $kind)
                $wanted = @($from."include$kind" | Where-Object { $_ -and $_ -notin $spared })
                $reach = if ($field -eq 'users') { $to.includeUsers } else { $to."include$kind" }
                if ($kind -in 'Platforms', 'Locations') {
                    # Without this condition, a policy applies everywhere.
                    if (!$from."include$kind") { $wanted = @('All') }
                    if (!$reach) { $reach = @('All') }
                }
                foreach ($id in $wanted) {
                    if ($kind -eq 'Applications' -and 'Office365' -in $reach -and $id -in $officeApps) { continue }
                    if ('All' -notin $reach -and $id -notin $to."include$kind") { continue candidate }
                }
                if ($field -ne 'users' -and $wanted -and !($wanted | Where-Object { $_ -notin $leftOut })) { continue candidate }
                foreach ($id in $to."exclude$kind") {
                    if (!$id -or $id -in $spared -or ($id -in $expected -and $id -notin $wanted)) { continue }
                    # An application or a platform that the first policy doesn't target changes nothing.
                    $distinct = ($kind -eq 'Platforms' -and 'all' -notin $wanted) -or ($kind -eq 'Applications' -and $namedApps -and $id -as [guid])
                    if ($distinct -and $id -notin $wanted) { continue }
                    $extra.Add("$($kind.ToLower()) $(Get-MtSafeMarkdown $id)")
                }
            }
            if ($other.clientAppTypes -and 'all' -notin $other.clientAppTypes) {
                $clients = if (!$source.clientAppTypes -or 'all' -in $source.clientAppTypes) { $modern + 'exchangeActiveSync' + 'other' } else { $source.clientAppTypes }
                $missing = @($clients | Where-Object { $_ -notin $other.clientAppTypes })
                if ($missing.Count -eq $clients.Count -or ($missing | Where-Object { $_ -in $modern })) { continue }
                if ($missing) { $extra.Add("clients $($missing -join ', ')") }
            }
            foreach ($target in 'includeUserActions', 'includeAuthenticationContextClassReferences') {
                if ($source.applications.$target | Where-Object { $_ -notin $other.applications.$target }) { continue candidate }
            }
            if ($fallback.Unread) {
                if (!$partial) { $partial = "$($fallback.Description) may still apply, depending on its filter." }
                continue
            }
            if ($extra.Count) {
                $partial = "$($fallback.Description) also applies, but leaves out $($extra -join ', ')."
                continue
            }
            $cover = $fallback.Description
            break
        }
        if ($cover) {
            $details.Add("$($gap.Description). $cover still applies to unregistered devices.")
        } elseif ($partial) {
            $details.Add("$($gap.Description). $partial")
            $review = $true
        } else {
            $details.Add("$($gap.Description). No other policy covers the same users and resources on unregistered devices.")
            $failed = $true
        }
    }

    if ($accountsUnread -and ($failed -or $review)) {
        $details.Add('The configured emergency access accounts could not be read, so their exclusions are counted too.')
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
    Add-MtTestResultDetail -Result ("Well done. No device filter leaves unregistered devices without a requirement." + $list)
    return $true
}
