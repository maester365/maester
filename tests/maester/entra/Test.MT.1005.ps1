function Test-MtCaEmergencyAccessExists {
    <#
    .Synopsis
    Checks whether Conditional Access policies exclude or explicitly include emergency access accounts or groups.

    .Description
    Exclude emergency access accounts or groups from policies that could block emergency sign-in.
    An explicit inclusion satisfies this check only in a dedicated policy: one that targets nothing but the emergency
    access accounts and groups and requires only MFA or an authentication strength. Any other policy, such as one that
    also targets other users or requires a compliant device, an approved app, token protection or Block, must exclude them.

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
        Contributor = ('merill', 'thomas-s-schmidt', 'SamErde', 'bubbletroubles', 'julien-ly', 'Dfrank77')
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

    # An explicit inclusion only counts in a dedicated policy. Microsoft's guidance is to exclude emergency access
    # accounts from policies that block or restrict sign-in. A policy that targets only those accounts and asks only for
    # MFA or an authentication strength is the one inclusion that keeps them usable, relying on the phishing-resistant
    # method registered on them. A policy that also targets other users, roles or guests, or that requires Block, a
    # compliant or joined device, an approved app, terms of use, a custom control or token protection (which needs a
    # registered device), must exclude them instead.
    $IsDedicatedEmergencyPolicy = {
        param ($Policy, [string[]] $UserIds, [string[]] $GroupIds)
        $Users = $Policy.conditions.users
        $IncludedUsers = @($Users.includeUsers | Where-Object { $_ -and $_ -ne 'None' })
        $IncludedGroups = @($Users.includeGroups | Where-Object { $_ })
        $Grant = $Policy.grantControls
        $BuiltInControls = @($Grant.builtInControls | Where-Object { $_ })
        ($IncludedUsers.Count + $IncludedGroups.Count) -gt 0 -and
        @($IncludedUsers | Where-Object { $_ -notin $UserIds }).Count -eq 0 -and
        @($IncludedGroups | Where-Object { $_ -notin $GroupIds }).Count -eq 0 -and
        @($Users.includeRoles | Where-Object { $_ }).Count -eq 0 -and
        -not $Users.includeGuestsOrExternalUsers -and
        @($BuiltInControls | Where-Object { $_ -ne 'mfa' }).Count -eq 0 -and
        @($Grant.customAuthenticationFactors | Where-Object { $_ }).Count -eq 0 -and
        @($Grant.termsOfUse | Where-Object { $_ }).Count -eq 0 -and
        -not $Policy.sessionControls.secureSignInSession.isEnabled -and
        ($BuiltInControls -contains 'mfa' -or $null -ne $Grant.authenticationStrength)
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
        # Every user or group excluded as often as the detected one counts as an emergency access account, so a dedicated
        # policy for two emergency access accounts doesn't read as one that targets another user
        $TopCount = [Math]::Max([int]$ExcludedUsers, [int]$ExcludedGroups)
        $TopUserIds = @($ExcludedUserIds | Group-Object -NoElement | Where-Object { $_.Count -eq $TopCount } | Select-Object -ExpandProperty Name)
        $TopGroupIds = @($policies.conditions.users.excludeGroups | Group-Object -NoElement | Where-Object { $_.Count -eq $TopCount } | Select-Object -ExpandProperty Name)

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
            if ($EmergencyAccessUUIDType -eq 'user') {
                $Dedicated = & $IsDedicatedEmergencyPolicy -Policy $_ -UserIds $TopUserIds -GroupIds $TopGroupIds
                $CheckId -notin $Users.excludeUsers -and -not ($Dedicated -and $CheckId -in $Users.includeUsers)
            } else {
                $Dedicated = & $IsDedicatedEmergencyPolicy -Policy $_ -UserIds $TopUserIds -GroupIds $TopGroupIds
                $CheckId -notin $Users.excludeGroups -and -not ($Dedicated -and $CheckId -in $Users.includeGroups)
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

        $testResult = "Automatically detected emergency access`n`n* $($EmergencyAccessUUIDType): $detected`n`nThese Conditional Access policies could block the emergency access $($EmergencyAccessUUIDType). Exclude it, or include it only in a dedicated policy that targets just the emergency access accounts and requires only MFA or an authentication strength:`n`n%TestResult%"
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

        $EmergencyUserIds = @($ResolvedEmergencyAccessUsers | ForEach-Object { $_.ObjectId })
        $EmergencyGroupIds = @($ResolvedEmergencyAccessGroups | ForEach-Object { $_.ObjectId })

        # Resolve the groups each configured account or group belongs to (transitively), as MT.1191 does, so an account
        # excluded or included through (nested) group membership is recognised, not only a direct user or group entry.
        $AccountGroupIds = @{}
        foreach ($account in $ResolvedEmergencyAccessAccounts) {
            $endpoint = if ($account.type -eq 'group') { "groups/$($account.ObjectId)/transitiveMemberOf" } else { "users/$($account.ObjectId)/transitiveMemberOf" }
            try {
                $memberOf = Invoke-MtGraphRequest -RelativeUri $endpoint -Select 'id' -ErrorAction Stop
                $AccountGroupIds[$account.ObjectId] = @($memberOf.id | Where-Object { $_ })
            } catch {
                Write-Warning "Could not get the group memberships of emergency access $($account.type) $($account.ObjectId). Error: $_"
                $AccountGroupIds[$account.ObjectId] = @()
            }
        }

        # A parent group counts as an emergency access group in a dedicated policy only when every one of its members is a
        # configured emergency access account or group; otherwise including it would also target other users.
        $DedicatedGroupIds = @($EmergencyGroupIds)
        $AllIncludedGroups = @($policies.conditions.users.includeGroups | Where-Object { $_ })
        $ParentGroupIds = @($AccountGroupIds.Values | ForEach-Object { $_ } | Where-Object { $_ -in $AllIncludedGroups -and $_ -notin $EmergencyGroupIds } | Sort-Object -Unique)
        foreach ($groupId in $ParentGroupIds) {
            try {
                $members = Invoke-MtGraphRequest -RelativeUri "groups/$groupId/transitiveMembers" -Select 'id' -ErrorAction Stop
                $memberIds = @($members.id | Where-Object { $_ })
                $nestedEmergencyGroupIds = @($AccountGroupIds.Values | ForEach-Object { $_ })
                $others = @($memberIds | Where-Object { $_ -notin $EmergencyUserIds -and $_ -notin $EmergencyGroupIds -and $_ -notin $nestedEmergencyGroupIds })
                if ($memberIds.Count -gt 0 -and $others.Count -eq 0) { $DedicatedGroupIds += $groupId }
            } catch {
                Write-Warning "Could not get the members of group $groupId. Error: $_"
            }
        }

        # Find policies that don't exclude a configured user or group (directly or through a group) and don't include it
        # (directly or through a group) in a dedicated policy
        $policiesWithoutEmergency = $policies | Where-Object {
            $Users = $_.conditions.users
            $ExcludeGroups = @($Users.excludeGroups)
            $IncludeGroups = @($Users.includeGroups)
            $Dedicated = & $IsDedicatedEmergencyPolicy -Policy $_ -UserIds $EmergencyUserIds -GroupIds $DedicatedGroupIds
            $Missing = $ResolvedEmergencyAccessAccounts | Where-Object {
                $id = $_.ObjectId
                $direct = if ($_.type -eq 'group') { $ExcludeGroups } else { @($Users.excludeUsers) }
                $directInclude = if ($_.type -eq 'group') { $IncludeGroups } else { @($Users.includeUsers) }
                $parents = @($AccountGroupIds[$id])
                $excluded = ($id -in $direct) -or @($parents | Where-Object { $_ -in $ExcludeGroups }).Count -gt 0
                $included = ($id -in $directInclude) -or @($parents | Where-Object { $_ -in $IncludeGroups }).Count -gt 0
                -not ($excluded -or ($Dedicated -and $included))
            }
            [bool]$Missing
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
            $testResult += "`n`nThese Conditional Access policies could block one or more of the configured emergency access accounts and groups. Exclude them, or include them only in a dedicated policy that targets just the emergency access accounts and requires only MFA or an authentication strength:`n`n%TestResult%"
            Add-MtTestResultDetail -GraphObjects $policiesWithoutEmergency -GraphObjectType ConditionalAccess -Result $testResult
            return $result
        }
    }
}
