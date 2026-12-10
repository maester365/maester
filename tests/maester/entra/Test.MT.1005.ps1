function Test-MtCaEmergencyAccessExists {
    <#
    .Synopsis
    Checks whether Conditional Access policies exclude or explicitly include emergency access accounts or groups.

    .Description
    Exclude emergency access accounts or groups from policies that could block emergency sign-in.
    A policy that explicitly includes an emergency access account or group satisfies this check for that user or group,
    unless the policy uses the Block grant control. A Block policy must exclude the emergency access accounts and groups.

    Learn more:
    https://learn.microsoft.com/entra/identity/role-based-access-control/security-emergency-access

    .Example
    Test-MtCaEmergencyAccessExists

    .LINK
    https://maester.dev/docs/commands/Test-MtCaEmergencyAccessExists
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Exists is not a plural.')]
    [MaesterTest(
        Id = 'MT.1005',
        Title = 'All Conditional Access policies exclude or explicitly include at least one emergency/break glass account or group.',
        Product = 'entra',
        Feature = 'conditional-access',
        Area = 'privileged-access',
        ResourceType = 'ConditionalAccessPolicy',
        Severity = 'High',
        UserImpact = 'Low',
        ImplementationCost = 'Low',
        Mitre = 'None',
        Service = 'Graph',
        License = 'AAD_PREMIUM',
        Author = 'f-bader',
        Contributor = ('merill', 'thomas-s-schmidt', 'SamErde', 'bubbletroubles')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        # Emergency access (break glass) accounts and groups, from the EmergencyAccessAccounts setting.
        [MaesterParameter(Setting = 'EmergencyAccessAccounts')]
        [object[]] $EmergencyAccessAccounts = @()
    )

    # Only check policies that are not related to authentication context (the state of policy does not have to be enabled)
    $policies = Get-MtConditionalAccessPolicy | Where-Object { -not $_.conditions.applications.includeAuthenticationContextClassReferences }

    # Remove policies that are scoped to service principals, agent identities or agent users. None of them can apply to a
    # human emergency access account, and Graph doesn't allow a user exclusion on a policy that targets agent users.
    $policies = $policies | Where-Object {
        -not $_.conditions.clientApplications.includeServicePrincipals -and
        -not $_.conditions.clientApplications.includeAgentIdServicePrincipals -and
        -not $_.conditions.agents.includeAgentUsers -and
        $_.conditions.agents.agentFilter.mode -ne 'include'
    }

    $result = $false
    $PolicyCount = $policies | Measure-Object | Select-Object -ExpandProperty Count
    if (-not $EmergencyAccessAccounts -or $EmergencyAccessAccounts.Count -eq 0) {
        Write-Verbose "No emergency access accounts or groups defined in the Maester config. Use the default logic to detect emergency access accounts or groups."

        # Detection reads the exclusions of user-targeted policies, so without one there is nothing to detect
        if ($PolicyCount -eq 0) {
            Add-MtTestResultDetail -Result 'No user-targeted Conditional Access policy was found, so no emergency access account or group could be detected.'
            return $result
        }

        # GuestsOrExternalUsers names a category of users, not an account, so it can't be the emergency access account
        $ExcludedUserIds = @($policies.conditions.users.excludeUsers | Where-Object { $_ -ne 'GuestsOrExternalUsers' })
        $ExcludedUserObjectGUID = $ExcludedUserIds | Group-Object -NoElement | Sort-Object -Property Count -Descending | Select-Object -First 1 -ExpandProperty Name
        $ExcludedUsers = $ExcludedUserIds | Group-Object -NoElement | Sort-Object -Property Count -Descending | Select-Object -First 1 | Select-Object -ExpandProperty Count
        $ExcludedGroupObjectGUID = $policies.conditions.users.excludeGroups | Group-Object -NoElement | Sort-Object -Property Count -Descending | Select-Object -First 1 -ExpandProperty Name
        $ExcludedGroups = $policies.conditions.users.excludeGroups | Group-Object -NoElement | Sort-Object -Property Count -Descending | Select-Object -First 1 | Select-Object -ExpandProperty Count

        # If the number of excluded users is higher than the number of excluded groups, check the user object GUID
        $CheckId = $ExcludedGroupObjectGUID
        $EmergencyAccessUUIDType = 'group'
        if ($ExcludedUsers -gt $ExcludedGroups) {
            $EmergencyAccessUUIDType = 'user'
            $CheckId = $ExcludedUserObjectGUID
        }

        # Get displayName of the emergency access account or group
        if ($CheckId) {
            try {
                if ($EmergencyAccessUUIDType -eq 'user') {
                    $DisplayName = Invoke-MtGraphRequest -RelativeUri "users/$CheckId" -Select displayName | Select-Object -ExpandProperty displayName
                } else {
                    $DisplayName = Invoke-MtGraphRequest -RelativeUri "groups/$CheckId" -Select displayName | Select-Object -ExpandProperty displayName
                }
            } catch {
                Write-Verbose "Could not get the display name of emergency access $EmergencyAccessUUIDType $($CheckId): $_"
                $DisplayName = $null
            }

            Write-Verbose "Emergency access account or group: $CheckId"
            $detected = if ($DisplayName) { "$DisplayName ($CheckId)" } else { $CheckId }
        }

        # No policy excludes a specific user or group, so there is no candidate and no type to name
        if (-not $CheckId) {
            $testResult = "No emergency access account or group could be detected: none of these Conditional Access policies excludes a specific user or group.`n`n%TestResult%"
            Add-MtTestResultDetail -GraphObjects $policies -GraphObjectType ConditionalAccess -Result $testResult
            return $result
        }

        $policiesWithoutEmergency = $policies | Where-Object {
            $Users = $_.conditions.users
            # An explicit inclusion only counts when the policy can't block access. A Block policy that
            # targets the emergency access accounts would lock them out, so it must exclude them.
            $InclusionCounts = 'block' -notin @($_.grantControls.builtInControls)
            if ($EmergencyAccessUUIDType -eq 'user') {
                $CheckId -notin $Users.excludeUsers -and -not ($InclusionCounts -and $CheckId -in $Users.includeUsers)
            } else {
                $CheckId -notin $Users.excludeGroups -and -not ($InclusionCounts -and $CheckId -in $Users.includeGroups)
            }
        }
        if (-not $policiesWithoutEmergency) {
            $testResult = "Well done. All Conditional Access policies exclude or explicitly include the automatically detected emergency access $($EmergencyAccessUUIDType):`n`n* $($EmergencyAccessUUIDType): $detected`n"
            Add-MtTestResultDetail -Result $testResult
            return $true
        }

        $policiesWithoutEmergency | Select-Object -ExpandProperty displayName | Sort-Object | ForEach-Object {
            Write-Verbose "Conditional Access policy $_ could block emergency access $EmergencyAccessUUIDType"
        }

        $testResult = "Automatically detected emergency access`n`n* $($EmergencyAccessUUIDType): $detected`n`nThese Conditional Access policies could block the emergency access $($EmergencyAccessUUIDType). Exclude it, or include it explicitly in a policy that doesn't block access:`n`n%TestResult%"
        Add-MtTestResultDetail -GraphObjects $policiesWithoutEmergency -GraphObjectType ConditionalAccess -Result $testResult
        return $result

    } else {
        # Resolve emergency access accounts/groups to object IDs and get display names
        $ResolvedEmergencyAccessAccounts = @()
        foreach ($account in $EmergencyAccessAccounts) {
            # Use either Id or UserPrincipalName to identify the account / group and UserPrincipalName as fallback
            $identifier = if ($account.Id) { $account.Id } else { $account.UserPrincipalName }
            # Determine the type (user or group) while defaulting to 'user'
            $type = if ($account.Type) { $account.Type.ToLower() } else { 'user' }

            if ($identifier -match '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$') {
                # It's an object ID
                try {
                    $endpoint = if ($type -eq 'group') { "groups/$identifier" } else { "users/$identifier" }
                    $object = Invoke-MtGraphRequest -RelativeUri $endpoint -Select id, displayName -ErrorAction Stop
                    if ($object) {
                        Write-Verbose "Emergency access $type`: $($object.displayName) ($identifier)"
                        $ResolvedEmergencyAccessAccounts += @{ObjectId = $object.id; displayName = $object.displayName; type = $type }
                    } else {
                        Write-Warning "Could not resolve emergency access $type ID: $identifier"
                    }
                } catch {
                    Write-Warning "Could not resolve emergency access $type ID: $identifier. Error: $_"
                }
            } elseif ($identifier -match '^[^@]+@[^@]+\.[^@]+$') {
                # It's a UPN - could be user or group
                try {
                    $endpoint = if ($type -eq 'group') { "groups" } else { "users/$identifier" }
                    if ($type -eq 'group') {
                        # For groups, we need to filter by mail or mailNickname
                        $object = Invoke-MtGraphRequest -RelativeUri $endpoint -Filter "mail eq '$identifier' or mailNickname eq '$identifier'" -ErrorAction Stop | Select-Object -First 1
                    } else {
                        $object = Invoke-MtGraphRequest -RelativeUri $endpoint -Select id, displayName -ErrorAction Stop
                    }
                    if ($object) {
                        Write-Verbose "Emergency access $type`: $($object.displayName) ($($object.id))"
                        $ResolvedEmergencyAccessAccounts += @{ObjectId = $object.id; displayName = $object.displayName; type = $type }
                    } else {
                        Write-Warning "Could not resolve emergency access $type`: $identifier"
                    }
                } catch {
                    Write-Warning "Could not resolve emergency access $type`: $identifier. Error: $_"
                }
            } else {
                Write-Warning "Invalid identifier format for emergency access account: $identifier"
            }
        }
        Write-Verbose "Emergency access accounts or groups defined in the Maester config: $($EmergencyAccessAccounts.Count) entries"
        $UniqueResolvedEmergencyAccessAccounts = @()
        $ResolvedEmergencyAccessAccountKeys = @{}
        foreach ($account in $ResolvedEmergencyAccessAccounts) {
            $accountKey = "$($account.type):$($account.ObjectId)"
            if (-not $ResolvedEmergencyAccessAccountKeys.ContainsKey($accountKey)) {
                $ResolvedEmergencyAccessAccountKeys[$accountKey] = $true
                $UniqueResolvedEmergencyAccessAccounts += $account
            }
        }
        $ResolvedEmergencyAccessAccounts = $UniqueResolvedEmergencyAccessAccounts
        $ResolvedEmergencyAccessUsers = $ResolvedEmergencyAccessAccounts | Where-Object { $_.type -eq 'user' }
        $ResolvedEmergencyAccessGroups = $ResolvedEmergencyAccessAccounts | Where-Object { $_.type -eq 'group' }
        $EmergencyAccessAccountsUserCount = @($ResolvedEmergencyAccessUsers).Count
        $EmergencyAccessAccountsGroupCount = @($ResolvedEmergencyAccessGroups).Count

        if ($EmergencyAccessAccountsUserCount -eq 0 -and $EmergencyAccessAccountsGroupCount -eq 0) {
            Add-MtTestResultDetail -Result "Emergency access accounts or groups are configured in maester-config.json, but none could be resolved. Verify the configured Id or UserPrincipalName values."
            return $false
        }

        # Find policies that don't exclude a configured user or group and don't include it in a policy that can't block it
        $policiesWithoutEmergency = $policies | Where-Object {
            $Users = $_.conditions.users
            # An explicit inclusion only counts when the policy can't block access. A Block policy that
            # targets the emergency access accounts would lock them out, so it must exclude them.
            $InclusionCounts = 'block' -notin @($_.grantControls.builtInControls)
            $MissingUsers = $ResolvedEmergencyAccessUsers | Where-Object {
                $_.ObjectId -notin $Users.excludeUsers -and -not ($InclusionCounts -and $_.ObjectId -in $Users.includeUsers)
            }
            $MissingGroups = $ResolvedEmergencyAccessGroups | Where-Object {
                $_.ObjectId -notin $Users.excludeGroups -and -not ($InclusionCounts -and $_.ObjectId -in $Users.includeGroups)
            }
            $MissingUsers -or $MissingGroups
        }
        if ($policiesWithoutEmergency.Count -eq 0) {
            $result = $true
            $testResult = "All Conditional Access policies exclude or explicitly include the configured emergency access accounts or groups:`n`n"
            $ResolvedEmergencyAccessAccounts | ForEach-Object {
                $typeLabel = if ($_.type -eq 'group') { 'Group' } else { 'User' }
                if ($_.displayName) {
                    $testResult += "* $typeLabel`: $($_.displayName) ($($_.ObjectId))`n"
                } else {
                    $testResult += "* $typeLabel`: $($_.ObjectId)`n"
                }
            }
            Add-MtTestResultDetail -Result $testResult
            return $result
        } else {
            $testResult = "Configured emergency access accounts or groups:`n`n"
            $ResolvedEmergencyAccessAccounts | ForEach-Object {
                $typeLabel = if ($_.type -eq 'group') { 'Group' } else { 'User' }
                if ($_.displayName) {
                    $testResult += "* $typeLabel`: $($_.displayName) ($($_.ObjectId))`n"
                } else {
                    $testResult += "* $typeLabel`: $($_.ObjectId)`n"
                }
            }
            $testResult += "`n`nThese Conditional Access policies could block one or more of the configured emergency access accounts and groups. Exclude them, or include them explicitly in a policy that doesn't block access:`n`n%TestResult%"
            Add-MtTestResultDetail -GraphObjects $policiesWithoutEmergency -GraphObjectType ConditionalAccess -Result $testResult
            return $result
        }
    }
}
