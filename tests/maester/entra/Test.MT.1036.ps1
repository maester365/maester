function Get-ObjectDifference {
    <#
    .Synopsis
    This function compares to object arrays

    .Description
    Provides the differences in objects between two arrays of objects.

    .Example
    Get-ObjectDifference

    .LINK
    https://maester.dev/docs/commands/Get-ObjectDifference
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param (
        [System.Collections.ArrayList]$excludedObjects,
        [System.Collections.ArrayList]$includedObjects
    )

    # Only get unique values
    $excludedObjects = @($excludedObjects | Select-Object -Unique)
    $includedObjects = @($includedObjects | Select-Object -Unique)
    # Get all the objects that are excluded somewhere but included somewhere else
    $excludedObjectsWithFallback = $excludedObjects | Where-Object {
        $includedObjects -contains $_
    }
    # Get the differences between the two Arrays, so we can find which objects did not have a fallback
    $objectDifferences = @($excludedObjects | Where-Object {
            $excludedObjectsWithFallback -notcontains $_
    })

    return $objectDifferences
}

function Get-RelatedPolicy {
    <#
    .Synopsis
    Provides MarkDown text for specific array of objects

    .Description
    Returns a structured MarkDown string resolving objects

    .Example
    Get-RelatedPolicy

    .LINK
    https://maester.dev/docs/commands/Get-RelatedPolicy
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [System.Collections.ArrayList]$Arr,
        [String]$ObjName
    )
    $result = ''

    # Check each policy in the array
    foreach ($obj in $Arr) {
        # Check if the excluded object is present in the policy
        if ($obj.ExcludedObjects -contains $ObjName) {
            $result += "        > Excluded in policy '$($obj.PolicyName)'`n"
        }
    }

    return $result
}

function Test-MtCaGap {
    <#
    .Synopsis
    This function checks if all objects found in policy exclusions are found in policy inclusions.

    .Description
    Checks for gaps in Conditional Access policies, by looking for excluded objects which are not specifically included
    in another Conditional Access policy. Instead of looking at the historical sign-ins to find gaps, we try to spot possibly
    overlooked exclusions which do not have a fallback.

    An exclusion from a policy that blocks access needs no fallback: it is how such a policy allows the excluded
    objects, so it is not a gap. The configured emergency access accounts and groups are skipped, because they are
    meant to be excluded without a fallback.
    The Directory Synchronization Accounts role is skipped too, because Microsoft says to exclude it when Microsoft
    Entra Connect or Microsoft Entra Connect Cloud Sync is in use.

    A filter includes or excludes by rule, so an excluding filter's fallback is confirmed only when another enabled
    policy includes the same kind of filter with the same rule. Other excluding filters are listed for review. When
    they are the only open item, the result is marked Investigate and the function returns $null, so NUnit/JUnit
    exports ignore it instead of reporting a pass. A filter whose rule is in ExcludedFilterRules is skipped.

    .Example
    Test-MtCaGap

    .LINK
    https://maester.dev/docs/commands/Test-MtCaGap
    #>
    [MaesterTest(
        Id = 'MT.1036',
        Title = 'All excluded objects should have a fallback include in another policy.',
        Product = 'entra',
        Feature = 'conditional-access',
        Area = 'access-control',
        ResourceType = 'ConditionalAccessPolicy',
        Severity = 'Medium',
        UserImpact = 'Low',
        ImplementationCost = 'Medium',
        Mitre = 'T1078.004',
        Service = 'Graph',
        Author = 'RobbeVandenDaele',
        Contributor = ('soulemike', 'weyCC81', 'thomas-s-schmidt', 'Dfrank77')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        # Emergency access (break glass) accounts and groups, from the EmergencyAccessAccounts setting. Their
        # exclusions need no fallback.
        [MaesterParameter(Setting = 'EmergencyAccessAccounts')]
        [object[]] $EmergencyAccessAccounts = @(),

        # Filter rules an administrator has reviewed and wants this check to ignore, written as in the policy.
        [string[]] $ExcludedFilterRules = @()
    )

    $result = $false
    $testDescription = 'All excluded objects should have a fallback include in another policy'

    # Get the enabled Conditional Access policies
    $policies = Get-MtConditionalAccessPolicy | Where-Object { $_.state -eq 'enabled' }
    Write-Verbose "Retrieved Conditional Access policies:`n $policies"

    # Variables related to users
    [System.Collections.ArrayList]$excludedUsers = @()
    [System.Collections.ArrayList]$includedUsers = @()
    [System.Collections.ArrayList]$differencesUsers = @()
    # Variables related to groups
    [System.Collections.ArrayList]$excludedGroups = @()
    [System.Collections.ArrayList]$includedGroups = @()
    [System.Collections.ArrayList]$differencesGroups = @()
    # Variables related to Roles
    [System.Collections.ArrayList]$excludedRoles = @()
    [System.Collections.ArrayList]$includedRoles = @()
    [System.Collections.ArrayList]$differencesRoles = @()
    # Variables related to guest and external user types: one value per type and external tenant scope
    [System.Collections.ArrayList]$excludedGuestTypes = @()
    [System.Collections.ArrayList]$differencesGuestTypes = @()
    # Each policy's included and excluded guest types. A policy's exclusion overrides its own include, so only an
    # include from a policy that does not also exclude the same type and tenants is a fallback.
    [System.Collections.ArrayList]$guestTypeScopes = @()
    # Variables related to filters. A filter includes or excludes by rule, so an excluding filter's fallback is
    # confirmed only when another enabled policy includes the same kind of filter with the same rule.
    [System.Collections.ArrayList]$excludedFilters = @()
    [System.Collections.ArrayList]$includedFilters = @()
    # Variables related to Applications
    [System.Collections.ArrayList]$excludedApplications = @()
    [System.Collections.ArrayList]$includedApplications = @()
    [System.Collections.ArrayList]$differencesApplications = @()
    # Variables related to ServicePrincipals
    [System.Collections.ArrayList]$excludedServicePrincipals = @()
    [System.Collections.ArrayList]$includedServicePrincipals = @()
    [System.Collections.ArrayList]$differencesServicePrincipals = @()
    # Variables related to agent identities (agent identities are service principals, targeted through their own condition)
    [System.Collections.ArrayList]$excludedAgentIdentities = @()
    [System.Collections.ArrayList]$includedAgentIdentities = @()
    [System.Collections.ArrayList]$differencesAgentIdentities = @()
    # Variables related to agent users (agents' user accounts, targeted through the agents condition)
    [System.Collections.ArrayList]$excludedAgentUsers = @()
    [System.Collections.ArrayList]$includedAgentUsers = @()
    [System.Collections.ArrayList]$differencesAgentUsers = @()
    # Variables related to Locations
    [System.Collections.ArrayList]$excludedLocations = @()
    [System.Collections.ArrayList]$includedLocations = @()
    [System.Collections.ArrayList]$differencesLocations = @()
    # Variables related to Platforms
    [System.Collections.ArrayList]$excludedPlatforms = @()
    [System.Collections.ArrayList]$includedPlatforms = @()
    [System.Collections.ArrayList]$differencesPlatforms = @()
    # Mapping array
    [System.Collections.ArrayList]$mappingArray = @()

    # A guest or external user condition as one value per type and tenant scope, such as
    # 'b2bCollaborationGuest (all external tenants)'. Its tenants apply to every type it lists. A condition without
    # externalTenants covers all external tenants, as MT.1016 reads it.
    $getGuestTypeValues = {
        param ($Condition)
        $types = @(([string]$Condition.GuestOrExternalUserTypes) -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $_ -ne 'none' })
        if ($types.Count -eq 0) { return }
        $kind = [string]$Condition.ExternalTenants.MembershipKind
        $members = @($Condition.ExternalTenants.Members | Where-Object { $_ })
        $scopes = if ($kind -eq 'enumerated' -and $members.Count -gt 0) {
            @($members | ForEach-Object { "tenant $_" })
        } elseif (-not $kind -or $kind -eq 'all') {
            @('all external tenants')
        } else {
            @("$kind external tenants")
        }
        foreach ($type in $types) {
            foreach ($scope in $scopes) { "$type ($scope)" }
        }
    }
    $allGuestTypes = @('internalGuest', 'b2bCollaborationGuest', 'b2bCollaborationMember', 'b2bDirectConnectUser', 'otherExternalUser', 'serviceProvider')

    # A policy's filters: one object per filter it has.
    $getPolicyFilters = {
        param ($Policy)
        $filters = [ordered]@{
            'Device filter'            = $Policy.Conditions.Devices.DeviceFilter
            'Application filter'       = $Policy.Conditions.Applications.ApplicationFilter
            'Service principal filter' = $Policy.Conditions.ClientApplications.ServicePrincipalFilter
            'Agent identity filter'    = $Policy.Conditions.ClientApplications.AgentIdServicePrincipalFilter
            'Agent user filter'        = $Policy.Conditions.Agents.AgentFilter
        }
        foreach ($kind in $filters.Keys) {
            $filter = $filters[$kind]
            if ($null -eq $filter) { continue }
            [PSCustomObject]@{
                Kind       = $kind
                Mode       = [string]$filter.Mode
                Rule       = [string]$filter.Rule
                PolicyName = $Policy.DisplayName
            }
        }
    }

    # Get all the objects for all policies
    $policies | ForEach-Object {
        # A block policy's exclusions are the objects it allows, not gaps (issue 3024). Its includes still count
        # as a fallback for another policy's exclusions.
        $isBlockPolicy = @($_.GrantControls.BuiltInControls) -contains 'block'

        # Save all interesting objects for later use
        $_.Conditions.Users.IncludeUsers | ForEach-Object { $includedUsers.Add($_) | Out-Null }
        $_.Conditions.Users.IncludeGroups | ForEach-Object { $includedGroups.Add($_) | Out-Null }
        $_.Conditions.Users.IncludeRoles | ForEach-Object { $includedRoles.Add($_) | Out-Null }
        $includedGuestValues = @(& $getGuestTypeValues $_.Conditions.Users.IncludeGuestsOrExternalUsers)
        # The older includeUsers value GuestsOrExternalUsers includes every type for all external tenants.
        if (@($_.Conditions.Users.IncludeUsers) -contains 'GuestsOrExternalUsers') {
            $includedGuestValues += @($allGuestTypes | ForEach-Object { "$_ (all external tenants)" })
        }
        $excludedGuestValues = @(& $getGuestTypeValues $_.Conditions.Users.ExcludeGuestsOrExternalUsers)
        # The older excludeUsers value GuestsOrExternalUsers excludes every type for all external tenants, so this
        # policy's own guest includes don't count.
        $policyExcludedGuestValues = $excludedGuestValues
        if (@($_.Conditions.Users.ExcludeUsers) -contains 'GuestsOrExternalUsers') {
            $policyExcludedGuestValues += @($allGuestTypes | ForEach-Object { "$_ (all external tenants)" })
        }
        $guestTypeScopes.Add([PSCustomObject]@{ Included = $includedGuestValues; Excluded = $policyExcludedGuestValues }) | Out-Null
        $_.Conditions.Applications.IncludeApplications | ForEach-Object { $includedApplications.Add($_) | Out-Null }
        $_.Conditions.ClientApplications.IncludeServicePrincipals | ForEach-Object { $includedServicePrincipals.Add($_) | Out-Null }
        $_.Conditions.ClientApplications.IncludeAgentIdServicePrincipals | ForEach-Object { $includedAgentIdentities.Add($_) | Out-Null }
        $_.Conditions.Agents.IncludeAgentUsers | ForEach-Object { $includedAgentUsers.Add($_) | Out-Null }
        $_.Conditions.Locations.IncludeLocations | ForEach-Object { $includedLocations.Add($_) | Out-Null }
        $_.Conditions.Platforms.IncludePlatforms | ForEach-Object { $includedPlatforms.Add($_) | Out-Null }
        $policyFilters = @(& $getPolicyFilters $_)
        $policyFilters | Where-Object { $_.Mode -eq 'include' } | ForEach-Object { $includedFilters.Add($_) | Out-Null }
        if ($isBlockPolicy) { return }

        $_.Conditions.Users.ExcludeUsers | ForEach-Object { $excludedUsers.Add($_) | Out-Null }
        $_.Conditions.Users.ExcludeGroups | ForEach-Object { $excludedGroups.Add($_) | Out-Null }
        # Role: 'Directory Synchronization Accounts' excluded
        # Policy: 'Multifactor authentication for Microsoft partners and vendors'
        $_.Conditions.Users.ExcludeRoles | Where-Object { $_ -ne 'd29b2b05-8046-44ba-8758-1e26182fcf32' } | ForEach-Object { $excludedRoles.Add($_) | Out-Null }
        $excludedGuestValues | ForEach-Object { $excludedGuestTypes.Add($_) | Out-Null }
        $_.Conditions.Applications.ExcludeApplications | ForEach-Object { $excludedApplications.Add($_) | Out-Null }
        $_.Conditions.ClientApplications.ExcludeServicePrincipals | ForEach-Object { $excludedServicePrincipals.Add($_) | Out-Null }
        $_.Conditions.ClientApplications.ExcludeAgentIdServicePrincipals | ForEach-Object { $excludedAgentIdentities.Add($_) | Out-Null }
        $_.Conditions.Agents.ExcludeAgentUsers | ForEach-Object { $excludedAgentUsers.Add($_) | Out-Null }
        $_.Conditions.Locations.ExcludeLocations | ForEach-Object { $excludedLocations.Add($_) | Out-Null }
        $_.Conditions.Platforms.ExcludePlatforms | ForEach-Object { $excludedPlatforms.Add($_) | Out-Null }
        # A filter that is not in include mode excludes whatever its rule matches, or its mode could not be read.
        $policyFilters | Where-Object { $_.Mode -ne 'include' } | ForEach-Object { $excludedFilters.Add($_) | Out-Null }

        # Create a mapping for each policy with excluded objects
        [System.Collections.ArrayList]$allExcluded = $_.Conditions.Users.ExcludeUsers + `
            $_.Conditions.Users.ExcludeGroups + `
            $_.Conditions.Users.ExcludeRoles + `
            $_.Conditions.Applications.ExcludeApplications + `
            $_.Conditions.ClientApplications.ExcludeServicePrincipals + `
            $_.Conditions.ClientApplications.ExcludeAgentIdServicePrincipals + `
            $_.Conditions.Agents.ExcludeAgentUsers + `
            $_.Conditions.Locations.ExcludeLocations + `
            $_.Conditions.Platforms.ExcludePlatforms + `
            $excludedGuestValues
        # Create the mapping
        $mapping = [PSCustomObject]@{
            PolicyName      = $_.DisplayName
            ExcludedObjects = $allExcluded
        }
        # Add the mapping to the array and clear variable
        $mappingArray += $mapping
        Clear-Variable -Name allExcluded
    }
    Write-Verbose "Created a mapping with all excluded objects for each policy:`n $mapping"

    # Find which objects are excluded without a fallback
    [System.Collections.ArrayList]$differencesUsers = @(Get-ObjectDifference -excludedObjects $excludedUsers -includedObjects $includedUsers)
    [System.Collections.ArrayList]$differencesGroups = @(Get-ObjectDifference -excludedObjects $excludedGroups -includedObjects $includedGroups)
    [System.Collections.ArrayList]$differencesRoles = @(Get-ObjectDifference -excludedObjects $excludedRoles -includedObjects $includedRoles)
    # Whether an enabled policy covers a guest or external user type: it includes the same type, for the same tenant or
    # for all external tenants, and does not exclude it as well. A type excluded for all external tenants is also
    # covered by a policy that includes it for all of them and excludes some tenants, when each of those tenants is
    # covered by another policy.
    # Each value is worked out once, so many policies and tenants stay quick.
    $guestTypeCoverage = @{}
    $isGuestTypeCovered = {
        param ($Value)
        if ($guestTypeCoverage.ContainsKey($Value)) { return $guestTypeCoverage[$Value] }
        $allTenants = $Value -replace ' \(tenant [^)]+\)$', ' (all external tenants)'
        $covered = $false
        foreach ($scope in $guestTypeScopes) {
            if ($scope.Excluded -contains $Value -or $scope.Excluded -contains $allTenants) { continue }
            if ($scope.Included -notcontains $Value -and $scope.Included -notcontains $allTenants) { continue }
            # The tenants this policy leaves out of the same type
            $leftOut = $scope.Excluded.Where({ ($_ -replace ' \(tenant [^)]+\)$', ' (all external tenants)') -eq $allTenants })
            if ($Value -ne $allTenants -or $leftOut.Where({ -not (& $isGuestTypeCovered $_) }).Count -eq 0) {
                $covered = $true
                break
            }
        }
        $guestTypeCoverage[$Value] = $covered
        return $covered
    }
    [System.Collections.ArrayList]$differencesGuestTypes = @($excludedGuestTypes | Select-Object -Unique | Where-Object { -not (& $isGuestTypeCovered $_) })
    [System.Collections.ArrayList]$differencesApplications = @(Get-ObjectDifference -excludedObjects $excludedApplications -includedObjects $includedApplications)
    [System.Collections.ArrayList]$differencesServicePrincipals = @(Get-ObjectDifference -excludedObjects $excludedServicePrincipals -includedObjects $includedServicePrincipals)
    [System.Collections.ArrayList]$differencesAgentIdentities = @(Get-ObjectDifference -excludedObjects $excludedAgentIdentities -includedObjects $includedAgentIdentities)
    [System.Collections.ArrayList]$differencesAgentUsers = @(Get-ObjectDifference -excludedObjects $excludedAgentUsers -includedObjects $includedAgentUsers)
    [System.Collections.ArrayList]$differencesLocations = @(Get-ObjectDifference -excludedObjects $excludedLocations -includedObjects $includedLocations)
    [System.Collections.ArrayList]$differencesPlatforms = @(Get-ObjectDifference -excludedObjects $excludedPlatforms -includedObjects $includedPlatforms)
    # Filters without a confirmed fallback: the rule or the mode could not be read, or no enabled policy includes the
    # same kind of filter with the same rule. Rules are compared character by character (ordinal), so case, spacing
    # and invisible characters count: -ceq follows the culture and treats some different rules as equal.
    [System.Collections.ArrayList]$unconfirmedFilters = @($excludedFilters | Where-Object {
            $filter = $_
            [string]::IsNullOrWhiteSpace($filter.Rule) -or $filter.Mode -ne 'exclude' -or
            @($includedFilters | Where-Object { $_.Kind -eq $filter.Kind -and [string]::Equals($_.Rule, $filter.Rule, [System.StringComparison]::Ordinal) }).Count -eq 0
        })
    # Reviewed rules are compared the same way, so a rule that changes is listed again. Blank entries are left out: a
    # rule that could not be read is never skipped.
    $skippedRules = [System.Collections.Generic.HashSet[string]]::new([string[]]@($ExcludedFilterRules | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }), [System.StringComparer]::Ordinal)
    $skippedRules.IntersectWith([string[]]@($unconfirmedFilters | ForEach-Object { $_.Rule }))
    [System.Collections.ArrayList]$unconfirmedFilters = @($unconfirmedFilters | Where-Object { -not $skippedRules.Contains($_.Rule) })
    Write-Verbose 'Finished searching for gaps in policies.'

    # Emergency access accounts and groups are meant to be excluded without a fallback (issue 3024).
    $emergencyAccessIds = @()
    $emergencyAccessError = $null
    if (@($EmergencyAccessAccounts | Where-Object { $_ }).Count -gt 0) {
        # If a configured account cannot be resolved, nothing is waived: every gap is still reported, with a note.
        try {
            $emergencyAccessIds = @(Get-MtEmergencyAccessAccount -Account $EmergencyAccessAccounts | ForEach-Object { [string]$_.ObjectId })
        } catch {
            $emergencyAccessError = $_.Exception.Message
        }
    }
    $skippedEmergencyAccess = @($differencesUsers) + @($differencesGroups) | Where-Object { [string]$_ -in $emergencyAccessIds }
    [System.Collections.ArrayList]$differencesUsers = @($differencesUsers | Where-Object { [string]$_ -notin $emergencyAccessIds })
    [System.Collections.ArrayList]$differencesGroups = @($differencesGroups | Where-Object { [string]$_ -notin $emergencyAccessIds })

    # Check if all excluded objects have fallbacks
    if (
        $differencesUsers.Count -eq 0 `
            -and $differencesGroups.Count -eq 0 `
            -and $differencesRoles.Count -eq 0 `
            -and $differencesGuestTypes.Count -eq 0 `
            -and $differencesApplications.Count -eq 0 `
            -and $differencesServicePrincipals.Count -eq 0 `
            -and $differencesAgentIdentities.Count -eq 0 `
            -and $differencesAgentUsers.Count -eq 0 `
            -and $differencesLocations.Count -eq 0 `
            -and $differencesPlatforms.Count -eq 0 `
    ) {
        $result = $true
        $testResult = 'All excluded objects seem to have a fallback in other policies.'
        Write-Verbose 'All excluded objects seem to have a fallback in other policies.'
    } else {
        Write-Verbose 'Not all excluded objects seem to have a fallback in other policies.'
        # Add user objects to results
        if ($differencesUsers.Count -ne 0) {
            $testResult = "The following user objects did not have a fallback:`n`n"
            foreach ($Object in $differencesUsers) {
                try {
                    $DisplayName = (Invoke-MtGraphRequest -RelativeUri 'users' -ApiVersion v1.0 -UniqueId $Object -ErrorAction Stop).displayName
                } catch {
                    $DisplayName = "${Object} (Unable to resolve GUID)"
                }
                $testResult += "`n    User: ${DisplayName}`n"
                $testResult += Get-RelatedPolicy -Arr $mappingArray -ObjName $Object
            }
        }
        # Add group objects to results
        if ($differencesGroups.Count -ne 0) {
            $testResult += "The following group objects did not have a fallback:`n`n"
            foreach ($Object in $differencesGroups) {
                try {
                    $DisplayName = (Invoke-MtGraphRequest -RelativeUri 'groups' -ApiVersion v1.0 -UniqueId $Object -ErrorAction Stop).displayName
                } catch {
                    $DisplayName = "${Object} (Unable to resolve GUID)"
                }
                $testResult += "`n    Group: ${DisplayName}`n"
                $testResult += Get-RelatedPolicy -Arr $mappingArray -ObjName $Object
            }
        }
        # Add role objects to results
        if ($differencesRoles.Count -ne 0) {
            $testResult += "The following role objects did not have a fallback:`n`n"
            foreach ($Object in $differencesRoles) {
                try {
                    $DisplayName = (Invoke-MtGraphRequest -RelativeUri 'roleManagement/directory/roleDefinitions' -ApiVersion v1.0 -UniqueId $Object -ErrorAction Stop).displayName
                } catch {
                    $DisplayName = "${Object} (Unable to resolve GUID)"
                }
                $testResult += "`n    Role: ${DisplayName}`n"
                $testResult += Get-RelatedPolicy -Arr $mappingArray -ObjName $Object
            }
        }
        # Add guest and external user types to results
        if ($differencesGuestTypes.Count -ne 0) {
            $testResult += "The following guest or external user types did not have a fallback:`n`n"
            foreach ($Object in $differencesGuestTypes) {
                $testResult += "`n    Guest or external user type: ${Object}`n"
                $testResult += Get-RelatedPolicy -Arr $mappingArray -ObjName $Object
            }
        }
        # Add application objects to results
        if ($differencesApplications.Count -ne 0) {
            $testResult += "The following application objects did not have a fallback:`n`n"
            foreach ($Object in $differencesApplications) {
                try {
                    $DisplayName = (Invoke-MtGraphRequest -RelativeUri 'servicePrincipals' -ApiVersion v1.0 -Filter "appId eq '${Object}'" -ErrorAction Stop).displayName
                } catch {
                    $DisplayName = "${Object} (Unable to resolve GUID)"
                }
                $testResult += "`n    Application: ${DisplayName}`n"
                $testResult += Get-RelatedPolicy -Arr $mappingArray -ObjName $Object
            }
        }
        # Add service principal objects to results
        if ($differencesServicePrincipals.Count -ne 0) {
            $testResult += "The following service principal objects did not have a fallback:`n`n"
            foreach ($Object in $differencesServicePrincipals) {
                try {
                    $DisplayName = (Invoke-MtGraphRequest -RelativeUri 'servicePrincipals' -ApiVersion v1.0 -UniqueId $Object -ErrorAction Stop).displayName
                } catch {
                    $DisplayName = "${Object} (Unable to resolve GUID)"
                }
                $testResult += "`n    Service Principal: ${DisplayName}`n"
                $testResult += Get-RelatedPolicy -Arr $mappingArray -ObjName $Object
            }
        }
        # Add agent identity objects to results
        if ($differencesAgentIdentities.Count -ne 0) {
            $testResult += "The following agent identity objects did not have a fallback:`n`n"
            foreach ($Object in $differencesAgentIdentities) {
                try {
                    $DisplayName = (Invoke-MtGraphRequest -RelativeUri 'servicePrincipals' -ApiVersion v1.0 -UniqueId $Object -ErrorAction Stop).displayName
                } catch {
                    $DisplayName = "${Object} (Unable to resolve GUID)"
                }
                $testResult += "`n    Agent identity: ${DisplayName}`n"
                $testResult += Get-RelatedPolicy -Arr $mappingArray -ObjName $Object
            }
        }
        # Add agent user objects to results
        if ($differencesAgentUsers.Count -ne 0) {
            $testResult += "The following agent user objects did not have a fallback:`n`n"
            foreach ($Object in $differencesAgentUsers) {
                try {
                    $DisplayName = (Invoke-MtGraphRequest -RelativeUri 'users' -ApiVersion v1.0 -UniqueId $Object -ErrorAction Stop).displayName
                } catch {
                    $DisplayName = "${Object} (Unable to resolve GUID)"
                }
                $testResult += "`n    Agent user: ${DisplayName}`n"
                $testResult += Get-RelatedPolicy -Arr $mappingArray -ObjName $Object
            }
        }
        # Add location objects to results
        if ($differencesLocations.Count -ne 0) {
            $testResult += "The following location objects did not have a fallback:`n`n"
            foreach ($Object in $differencesLocations) {
                try {
                    $DisplayName = (Invoke-MtGraphRequest -RelativeUri 'identity/conditionalAccess/namedLocations' -ApiVersion v1.0 -UniqueId $Object -ErrorAction Stop).displayName
                } catch {
                    $DisplayName = "${Object} (Unable to resolve GUID)"
                }
                $testResult += "`n    Location: ${DisplayName}`n"
                $testResult += Get-RelatedPolicy -Arr $mappingArray -ObjName $Object
            }
        }
        # Add platform objects to results
        if ($differencesPlatforms.Count -ne 0) {
            $testResult += "The following platform objects did not have a fallback:`n`n"
            foreach ($Object in $differencesPlatforms) {
                $testResult += "`n    Platform: ${Object}`n"
                $testResult += Get-RelatedPolicy -Arr $mappingArray -ObjName $Object
            }
        }
    }
    # Filters are listed for review, not counted as gaps: two rules can match the same objects without being written
    # the same way. When nothing else is missing a fallback, the result needs a person to look at it.
    $needsReview = $result -and $unconfirmedFilters.Count -gt 0
    if ($result -and ($needsReview -or $skippedRules.Count -gt 0)) {
        $testResult = 'All excluded objects that can be compared seem to have a fallback in other policies.'
    }
    if ($unconfirmedFilters.Count -gt 0) {
        # A rule that could not be read has nothing to copy.
        $reviewText = if (@($unconfirmedFilters | Where-Object { -not [string]::IsNullOrWhiteSpace($_.Rule) }).Count -gt 0) { 'Review each one. To skip a rule you have reviewed, copy it with its quotes into the `ExcludedFilterRules` parameter:' } else { 'Review each one:' }
        $testResult += "`n`nA fallback could not be confirmed for the following filters. A fallback is confirmed only when another enabled policy includes the same kind of filter with the same rule. $reviewText`n`n"
        # One entry per kind, rule and whether the mode could be read, with every policy that uses it. The key is
        # ordinal, like the comparison, so two rules that only look the same stay apart.
        $listedFilters = [System.Collections.Specialized.OrderedDictionary]::new([System.StringComparer]::Ordinal)
        foreach ($filter in $unconfirmedFilters) {
            $key = "$($filter.Kind)`n$($filter.Mode -eq 'exclude')`n$($filter.Rule)"
            if (-not $listedFilters.Contains($key)) {
                # A rule is listed as a JSON string: on one line, exactly as written, and ready to copy into the config.
                $rule = ConvertTo-Json -InputObject $filter.Rule
                $text = if ([string]::IsNullOrWhiteSpace($filter.Rule)) { '(the rule could not be read)' } elseif ($filter.Mode -ne 'exclude') { "$rule (the mode could not be read)" } else { $rule }
                $listedFilters[$key] = [PSCustomObject]@{ Line = "$($filter.Kind): $text"; Excludes = ($filter.Mode -eq 'exclude'); Policies = [System.Collections.ArrayList]@() }
            }
            $listedFilters[$key].Policies.Add($filter.PolicyName) | Out-Null
        }
        foreach ($listed in $listedFilters.Values) {
            $testResult += "`n    $($listed.Line)`n"
            # A filter whose mode could not be read may not exclude at all, so its policies are only named.
            $where = if ($listed.Excludes) { 'Excluded in policy' } else { 'In policy' }
            foreach ($policyName in $listed.Policies) {
                $testResult += "        > $where '$policyName'`n"
            }
        }
    }
    if ($emergencyAccessError) {
        $testResult += "`n`nThe emergency access accounts setting could not be resolved, so no exclusion was skipped as an emergency access account: $(Get-MtSafeMarkdown -Text $emergencyAccessError)"
    }
    if (@($skippedEmergencyAccess).Count -gt 0) {
        $testResult += "`n`n$(@($skippedEmergencyAccess | Select-Object -Unique).Count) excluded object(s) are configured emergency access accounts or groups, which need no fallback, so they were skipped."
    }
    if ($skippedRules.Count -gt 0) {
        $testResult += "`n`n$($skippedRules.Count) filter rule(s) are in the ``ExcludedFilterRules`` parameter, so they were skipped."
    }
    if ($needsReview) {
        Add-MtTestResultDetail -Description $testDescription -Result $testResult -Investigate
        # NUnit/JUnit exports an Investigate result from the return value: $true would be exported as a pass.
        return $null
    }
    Add-MtTestResultDetail -Description $testDescription -Result $testResult

    return $result
}
