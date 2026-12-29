function Test-MtExoOwaAttachmentRestriction {
    <#
    .SYNOPSIS
    Checks whether Outlook on the web limits attachments when Conditional Access enforces app restrictions.

    .DESCRIPTION
    Compares enabled Conditional Access policies for Exchange browser sessions with Outlook on the web
    mailbox policies. A device requirement that blocks unmanaged devices for everyone also satisfies the check.
    The check reports scope limits without reading individual mailbox assignments.

    .EXAMPLE
    Invoke-MtTest -Id MT.1322

    .LINK
    https://maester.dev/docs/tests/MT.1322
    #>
    [MaesterTest(
        Id = 'MT.1322',
        Title = 'Outlook on the web should limit attachments on unmanaged devices when Conditional Access enforces app restrictions.',
        Product = 'exchange',
        RelatedProduct = 'entra',
        Feature = 'outlook',
        Area = 'access-control',
        ResourceType = 'Tenant',
        Severity = 'Medium',
        UserImpact = 'Medium',
        ImplementationCost = 'Medium',
        Mitre = 'T1114.002',
        Service = ('Graph', 'ExchangeOnline'),
        License = 'AAD_PREMIUM',
        Author = 'julien-ly'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    try {
        $resource = 'Conditional Access policies in Microsoft Graph'
        $policies = @(Get-MtConditionalAccessPolicy -ErrorAction Stop)
        $resource = 'Outlook on the web mailbox policies in Exchange Online'
        $mailboxPolicies = @(Get-MtExo -Request OwaMailboxPolicy -ErrorAction Stop)
    } catch {
        if ($_.Exception.Response.StatusCode -in 401, 403 -or $_.Exception.StatusCode -in 401, 403 -or
            $_.Exception -is [System.UnauthorizedAccessException]) {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result "Access to $resource was denied."
            return $null
        }
        throw
    }

    $targets = 'All', 'Office365', '00000002-0000-0ff1-ce00-000000000000'
    $deviceControls = 'compliantDevice', 'domainJoinedDevice'
    $devicePolicy = $null
    $deviceWithExclusions = $null
    $targetsAllUsers = $false
    $sessions = @()
    $uncertain = @()
    $notes = @()
    foreach ($policy in $policies) {
        if ($policy.state -in 'disabled', 'enabledForReportingButNotEnforced') { continue }
        $name = if ($policy.displayName) { Get-MtSafeMarkdown $policy.displayName } else { 'An unnamed policy' }
        if ($policy.state -ne 'enabled') {
            $uncertain += "$name has an unknown state."
            continue
        }
        $conditions = $policy.conditions
        $apps = $conditions.applications
        if ($apps.includeUserActions -or $apps.includeAuthenticationContextClassReferences -or
            $conditions.clientApplications.includeServicePrincipals -or $conditions.clientApplications.includeAgentIdServicePrincipals) { continue }
        if (-not ($apps.includeApplications | Where-Object { $_ -in $targets }) -or
            ($apps.excludeApplications | Where-Object { $_ -in $targets }) -or
            -not ($conditions.clientAppTypes | Where-Object { $_ -in 'browser', 'all' })) { continue }

        $users = $conditions.users
        if ('None' -in $users.includeUsers -or 'All' -in $users.excludeUsers) { continue }
        $guests = $users.excludeGuestsOrExternalUsers
        $hasUsers = $users.includeUsers -or $users.includeGroups -or $users.includeRoles -or $users.includeGuestsOrExternalUsers
        $limits = @(
            if ('All' -notin $users.includeUsers) { 'selected users' }
            if (($users.excludeUsers | Where-Object { $_ -and $_ -ne 'None' }) -or $users.excludeGroups -or
                $users.excludeRoles -or $guests.externalTenants -or ($guests.guestOrExternalUserTypes -and $guests.guestOrExternalUserTypes -ne 'none')) { 'user exclusions' }
            if ($conditions.devices.deviceFilter.rule) { 'device filter' }
            if ($conditions.platforms.excludePlatforms -or ($conditions.platforms.includePlatforms -and
                'all' -notin $conditions.platforms.includePlatforms)) { 'platforms' }
            if ($conditions.locations.excludeLocations -or ($conditions.locations.includeLocations -and
                'All' -notin $conditions.locations.includeLocations)) { 'locations' }
            if ($conditions.signInRiskLevels -or $conditions.userRiskLevels -or $conditions.insiderRiskLevels) { 'risk levels' }
            if ($conditions.authenticationFlows.transferMethods | Where-Object { $_ -and $_ -ne 'none' }) { 'authentication flows' }
        )

        # A device must be mandatory. With OR, even one alternative such as MFA makes it optional.
        $grant = $policy.grantControls
        $controls = @($grant.builtInControls | Where-Object { $_ })
        $requiresDevice = ($controls | Where-Object { $_ -in $deviceControls }) -and (
            $grant.operator -eq 'AND' -or ($grant.operator -eq 'OR' -and
                -not ($controls | Where-Object { $_ -notin $deviceControls }) -and
                -not (Test-MtCaAdditionalOrGrant -GrantControls $grant))
        )
        $session = $policy.sessionControls.applicationEnforcedRestrictions.isEnabled -eq $true
        if (-not ($session -or $requiresDevice)) { continue }
        if (-not $hasUsers) {
            $uncertain += "$name has no identifiable user scope."
            continue
        }
        if ($apps.applicationFilter.rule) {
            $uncertain += "$name uses an application filter. Check whether it includes Exchange."
            continue
        }
        if ($limits.Count) { $notes += "$name has limited scope ($($limits -join ', '))." }
        if ($requiresDevice -and -not $limits.Count) { $devicePolicy = $name }
        if ($requiresDevice -and $limits.Count -eq 1 -and $limits[0] -eq 'user exclusions') { $deviceWithExclusions = $name }
        if ($session) {
            $sessions += $name
            if ('All' -in $users.includeUsers) { $targetsAllUsers = $true }
        }
    }

    $defaults = @($mailboxPolicies | Where-Object { $_.IsDefault -eq $true })
    $strict = 'ReadOnly', 'ReadOnlyPlusAttachmentsBlocked'
    $unknown = @($mailboxPolicies | Where-Object { [string]$_.ConditionalAccessPolicy -notin ($strict + 'Off') })
    $customOff = @($mailboxPolicies | Where-Object { $_.IsDefault -eq $false -and $_.ConditionalAccessPolicy -eq 'Off' })
    if ($mailboxPolicies.Count -gt 1) { $notes += 'This check does not read individual mailbox assignments.' }
    $plansUnreadable = [bool](Get-MtSession).CaPlanReadWarning
    if ($plansUnreadable) { $uncertain += 'Conditional Access policy plans could not be read.' }
    $detail = ($notes + $uncertain) -join ' '
    if ($detail) { $detail = " $detail" }

    # A missing plan can add protection, but cannot undo a device requirement already in force.
    $missingDefault = $defaults.Count -ne 1 -or ($mailboxPolicies | Where-Object { $_.IsDefault -isnot [bool] })
    if ($devicePolicy -and $mailboxPolicies) {
        if ($missingDefault) { $detail += ' Exchange did not identify a single default mailbox policy.' }
        elseif ($unknown.Count) { $detail += ' Exchange returned an unrecognized mailbox policy setting.' }
        Add-MtTestResultDetail -Result "Well done. $devicePolicy requires a compliant or hybrid joined device for all users accessing Exchange in a browser. Unmanaged devices cannot reach Outlook on the web.$detail"
        return $true
    }
    if ($missingDefault) {
        Add-MtTestResultDetail -Investigate -Result "Exchange did not identify a single default Outlook on the web mailbox policy.$detail"
        return $null
    }
    if ($unknown.Count) {
        $names = ($unknown | ForEach-Object { Get-MtSafeMarkdown ($_.Name ?? 'unnamed policy') }) -join ', '
        Add-MtTestResultDetail -Investigate -Result "ConditionalAccessPolicy is missing or unrecognized for $names.$detail"
        return $null
    }

    $setting = [string]$defaults[0].ConditionalAccessPolicy
    if (-not $sessions.Count) {
        if ($deviceWithExclusions -and $setting -ne 'Off') {
            Add-MtTestResultDetail -Investigate -Result "The default policy uses $setting. Check whether users excluded from $deviceWithExclusions can access Outlook on the web from unmanaged devices.$detail"
            return $null
        }
        if ($uncertain.Count) {
            Add-MtTestResultDetail -Investigate -Result "The default Outlook on the web policy uses $setting.$detail"
            return $null
        }
        if ($setting -eq 'Off') {
            Add-MtTestResultDetail -SkippedBecause NotApplicable -Result "Neither app enforced restrictions for Outlook on the web nor the default mailbox policy's attachment restrictions are enabled.$detail"
            return $null
        }
        Add-MtTestResultDetail -Result "The default Outlook on the web policy is set to $setting, but no enabled Conditional Access policy enforces app restrictions for Exchange in a browser.$detail"
        return $false
    }

    $scope = "App restrictions apply to Exchange browser sessions targeted by $($sessions -join ', ')."
    if ($setting -eq 'Off') {
        $customStrict = @($mailboxPolicies | Where-Object { $_.IsDefault -eq $false -and $_.ConditionalAccessPolicy -in $strict })
        if (-not $targetsAllUsers -and $customStrict.Count) {
            $names = ($customStrict | ForEach-Object { Get-MtSafeMarkdown ($_.Name ?? 'unnamed policy') }) -join ', '
            Add-MtTestResultDetail -Investigate -Result "$scope The default policy is set to Off. Check whether the targeted users have a restrictive custom mailbox policy ($names).$detail"
            return $null
        }
        if ($deviceWithExclusions -or $plansUnreadable) {
            Add-MtTestResultDetail -Investigate -Result "$scope The default policy is set to Off. Check whether a device requirement blocks unmanaged access for all targeted users.$detail"
            return $null
        }
        Add-MtTestResultDetail -Result "$scope The default Outlook on the web policy has ConditionalAccessPolicy set to Off, so it does not restrict attachment downloads.$detail"
        return $false
    }
    if ($customOff.Count) {
        $names = ($customOff | ForEach-Object { Get-MtSafeMarkdown ($_.Name ?? 'unnamed policy') }) -join ', '
        Add-MtTestResultDetail -Investigate -Result "$scope The default policy uses $setting. Check mailbox assignments for custom policies set to Off ($names).$detail"
        return $null
    }
    Add-MtTestResultDetail -Result "Well done. $scope For those sessions on unmanaged devices, the default Outlook on the web policy limits attachment downloads with $setting.$detail"
    return $true
}
