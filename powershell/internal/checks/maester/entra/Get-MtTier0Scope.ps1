function Get-MtTier0Scope {
    <#
    .SYNOPSIS
    Identifies the built-in Tier 0 roles and the groups that can obtain their access.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $names = @(
        'Application Administrator', 'Cloud Application Administrator', 'Conditional Access Administrator',
        'Domain Name Administrator', 'Global Administrator', 'Hybrid Identity Administrator',
        'Identity Governance Administrator', 'Intune Administrator', 'Partner Tier2 Support',
        'Privileged Authentication Administrator', 'Privileged Role Administrator', 'Security Administrator'
    )
    $roles = @{}
    foreach ($name in $names) {
        $role = Get-MtRoleInfo -RoleName ($name -replace ' ', '')
        if (-not $role.Id) { throw "Could not resolve the built-in role $name." }
        $roles[$role.Id] = $name
    }

    $directGroupIds = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $directory = Get-MtDirectoryRoleAssignment -RoleId @($roles.Keys) -ExpandPrincipal -ErrorAction Stop
    if (-not $directory.EligibleChecked) { throw 'Could not check eligible Entra role assignments.' }
    foreach ($assignment in $directory.Assignments) {
        if ($assignment.directoryScopeId -ne '/') { continue }
        if (-not $assignment.principalId) {
            throw 'Could not determine the principal of an Entra role assignment.'
        }
        if (-not $assignment.principal) { continue }
        if (-not $assignment.principal.'@odata.type') {
            throw 'Could not determine the type of an Entra role assignment principal.'
        }
        if ($assignment.principal.'@odata.type' -eq '#microsoft.graph.group') {
            $null = $directGroupIds.Add($assignment.principalId)
        }
    }

    # Azure is optional: declaring it as a required service would skip the Entra checks on Graph-only runs.
    $context = Get-MtTenantContext -Service Azure
    $root = $null
    $azureRoles = @{}
    $azureGroups = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $activeAzureGroups = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $azureGroupUses = @{}
    $coverage = 'Entra ID only. Azure was not assessed because it is not connected.'
    if ($context.Services.Azure) {
        $tenantId = $context.TenantId
        $azureTenantId = (Get-AzContext).Tenant.Id
        if (-not $tenantId -or -not $azureTenantId -or $azureTenantId -ne $tenantId) {
            $coverage = 'Entra ID only. Azure was not assessed because the Azure connection is not for the Graph tenant.'
        } else {
            $root = "/providers/Microsoft.Management/managementGroups/$tenantId"
            # Microsoft built-in role definition IDs, independent of the tenant and display language.
            $azureRoles = @{
                '8e3af657-a8ff-443c-a75c-2fe8c4bcb635' = 'Owner'
                '18d7d88d-d35e-4fb5-a5c3-7773c20a72d9' = 'User Access Administrator'
                'f58310d9-a9f6-439a-9e8d-f62e7b41a168' = 'Role Based Access Control Administrator'
            }
            # Both collections are read before either is used, so a denied read never leaves half of the Azure data.
            $azureAssignments = @{}
            $coverage = 'Checked Entra ID, Azure root scope (/), and the Azure tenant root management group.'
            try {
                foreach ($collection in 'roleAssignments', 'roleEligibilityScheduleInstances') {
                    $azureAssignments[$collection] = @(Get-MtAzureRoleAssignmentData -Scope $root `
                            -Collection $collection -IncludeInheritedRoot)
                }
            } catch [System.UnauthorizedAccessException] {
                Write-Verbose $_.Exception.Message
                $root = $null
                $azureAssignments = @{}
                $coverage = 'Entra ID only. Azure was not assessed because the account cannot read role assignments at the Azure tenant root management group.'
            }
            foreach ($collection in $azureAssignments.Keys) {
                foreach ($assignment in $azureAssignments[$collection]) {
                    $roleId = ($assignment.roleDefinitionId -split '/')[-1]
                    if (-not $azureRoles.ContainsKey($roleId)) { continue }
                    if (-not $assignment.principalType -or -not $assignment.principalId) {
                        throw 'Could not determine the principal of an Azure root role assignment.'
                    }
                    if ($assignment.principalType -ne 'Group') { continue }
                    $assignmentType = if ($collection -eq 'roleAssignments') { 'Active' } else { 'Eligible' }
                    $use = "$assignmentType Azure root $($azureRoles[$roleId])"
                    if (-not $azureGroupUses.ContainsKey($assignment.principalId)) {
                        $azureGroupUses[$assignment.principalId] = [System.Collections.Generic.List[string]]::new()
                    }
                    $null = $azureGroupUses[$assignment.principalId].Add($use)
                    $null = $azureGroups.Add($assignment.principalId)
                    if ($collection -eq 'roleAssignments') { $null = $activeAzureGroups.Add($assignment.principalId) }
                }
            }
            $directGroupIds.UnionWith($azureGroups)
        }
    }

    $properties = 'id', 'displayName', 'visibility', 'isAssignableToRole', 'isManagementRestricted',
        'groupTypes', 'onPremisesSyncEnabled', 'securityEnabled', 'mailEnabled'
    $groupsById = @{}
    if ($directGroupIds.Count) {
        try {
            $groups = @(Invoke-MtGraphRequest -RelativeUri 'groups' -UniqueId @($directGroupIds) `
                    -Select $properties -ErrorAction Stop)
        } catch {
            if (Test-MtGraphNotFoundError -ErrorRecord $_) { $groups = @() } else { throw }
        }
        foreach ($group in $groups) {
            if (-not $group.id -or $group.groupTypes -isnot [System.Collections.IList] -or
                $group.securityEnabled -isnot [bool] -or $group.mailEnabled -isnot [bool] -or
                ($null -ne $group.isAssignableToRole -and $group.isAssignableToRole -isnot [bool]) -or
                ($null -ne $group.isManagementRestricted -and $group.isManagementRestricted -isnot [bool])) {
                throw 'Graph returned incomplete Tier 0 group properties.'
            }
            $groupsById[$group.id] = $group
        }
    }

    $groupIds = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $existingDirectGroupIds = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($group in $groupsById.Values) {
        $null = $groupIds.Add($group.id)
        $null = $existingDirectGroupIds.Add($group.id)
    }

    $pimGroupIds = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $pimGroupEligibility = @{}
    foreach ($group in $groupsById.Values) {
        $isSecurityGroup = $group.securityEnabled -and -not $group.mailEnabled
        if ($group.onPremisesSyncEnabled -or $group.groupTypes -contains 'DynamicMembership' -or $group.isManagementRestricted -or
            (-not $isSecurityGroup -and $group.groupTypes -notcontains 'Unified')) {
            continue
        }
        $null = $pimGroupIds.Add($group.id)
        try {
            $eligibility = @(Invoke-MtGraphRequest `
                    -RelativeUri 'identityGovernance/privilegedAccess/group/eligibilityScheduleInstances' `
                    -Filter "groupId eq '$($group.id)'" -QueryParameters @{ '$expand' = 'principal' } -ErrorAction Stop)
        } catch {
            if (Test-MtGraphNotFoundError -ErrorRecord $_) { continue }
            throw
        }
        $pimGroupEligibility[$group.id] = $eligibility
        foreach ($instance in $eligibility) {
            if ($instance.memberType -eq 'group') { continue }
            if ($instance.accessId -notin 'member', 'owner') {
                throw "Incomplete PIM eligibility for group $($group.id)."
            }
            if (-not $instance.principal) { continue }
            foreach ($reference in Get-MtTier0GroupReference -Subjects $instance.principal `
                    -Use "Eligible $($instance.accessId) of $($group.id)") {
                $null = $groupIds.Add($reference.GroupId)
            }
        }
    }

    $nestedAzureGroupReferences = [System.Collections.Generic.List[object]]::new()
    foreach ($groupId in $activeAzureGroups) {
        $group = $groupsById[$groupId]
        if (-not $group) { continue }
        if ($group.groupTypes -contains 'DynamicMembership' -or $group.groupTypes -contains 'Unified' -or
            $group.isAssignableToRole) {
            continue
        }
        try {
            $nested = @(Invoke-MtGraphRequest `
                    -RelativeUri "groups/$groupId/transitiveMembers/microsoft.graph.group" `
                    -Select id -QueryParameters @{ '$count' = 'true'; '$top' = '999' } -ErrorAction Stop)
        } catch {
            if (Test-MtGraphNotFoundError -ErrorRecord $_) { continue }
            throw
        }
        foreach ($member in $nested) {
            if (-not $member.id) { throw "Missing nested group ID for Azure root role group $groupId." }
            $null = $groupIds.Add($member.id)
            $parent = $group.displayName ?? $groupId
            $nestedAzureGroupReferences.Add([pscustomobject]@{
                    GroupId = $member.id
                    Use     = "Nested member of active Azure root role group $parent"
                })
        }
    }

    [pscustomobject]@{
        DirectoryRoles            = $roles
        GroupIds                  = $groupIds
        DirectGroupIds            = $existingDirectGroupIds
        PimGroupIds               = $pimGroupIds
        PimGroupEligibility       = $pimGroupEligibility
        GroupsById                = $groupsById
        AzureRoot                 = $root
        AzureRoles                = $azureRoles
        AzureGroupIds             = @($azureGroups)
        AzureGroupUses            = $azureGroupUses
        ActiveAzureGroupIds       = $activeAzureGroups
        NestedAzureGroupReferences = $nestedAzureGroupReferences
        Coverage                  = $coverage
    }
}
