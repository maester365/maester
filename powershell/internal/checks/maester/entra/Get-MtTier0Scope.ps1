function Get-MtTier0Scope {
    <#
    .SYNOPSIS
    Identifies the built-in Tier 0 roles and their directly assigned active and eligible groups.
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

    $groupIds = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $directory = Get-MtDirectoryRoleAssignment -RoleId @($roles.Keys) -ExpandPrincipal -ErrorAction Stop
    if (-not $directory.EligibleChecked) { throw 'Could not check eligible Entra role assignments.' }
    foreach ($assignment in $directory.Assignments) {
        if (-not $assignment.principal.'@odata.type' -or -not $assignment.principalId) {
            throw 'Could not determine the principal of an Entra role assignment.'
        }
        if ($assignment.principal.'@odata.type' -eq '#microsoft.graph.group') {
            $null = $groupIds.Add($assignment.principalId)
        }
    }

    # Azure is optional: declaring it as a required service would skip the Entra checks on Graph-only runs.
    $context = Get-MtTenantContext -Service Azure
    $root = $null
    $azureRoles = @{}
    $azureGroups = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $activeAzureGroups = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $coverage = 'Entra ID only. Azure was not assessed because it is not connected.'
    if ($context.Services.Azure) {
        $tenantId = $context.TenantId
        if (-not $tenantId -or (Get-AzContext).Tenant.Id -ne $tenantId) {
            throw 'Connect Azure and Microsoft Graph to the same tenant before checking Tier 0 groups.'
        }
        $root = "/providers/Microsoft.Management/managementGroups/$tenantId"
        # Microsoft built-in role definition IDs, independent of the tenant and display language.
        $azureRoles = @{
            '8e3af657-a8ff-443c-a75c-2fe8c4bcb635' = 'Owner'
            '18d7d88d-d35e-4fb5-a5c3-7773c20a72d9' = 'User Access Administrator'
            'f58310d9-a9f6-439a-9e8d-f62e7b41a168' = 'Role Based Access Control Administrator'
        }
        foreach ($collection in 'roleAssignments', 'roleEligibilityScheduleInstances') {
            foreach ($assignment in Get-MtAzureRoleAssignmentData -Scope $root -Collection $collection) {
                if (-not $azureRoles.ContainsKey(($assignment.roleDefinitionId -split '/')[-1])) { continue }
                if (-not $assignment.principalType -or -not $assignment.principalId) {
                    throw 'Could not determine the principal of an Azure root role assignment.'
                }
                if ($assignment.principalType -ne 'Group') { continue }
                $null = $azureGroups.Add($assignment.principalId)
                if ($collection -eq 'roleAssignments') { $null = $activeAzureGroups.Add($assignment.principalId) }
            }
        }
        $groupIds.UnionWith($azureGroups)
        $coverage = 'Checked Entra ID and the Azure tenant root management group.'
    }

    [pscustomobject]@{
        DirectoryRoles      = $roles
        GroupIds            = $groupIds
        AzureRoot           = $root
        AzureRoles          = $azureRoles
        AzureGroupIds       = @($azureGroups)
        ActiveAzureGroupIds = $activeAzureGroups
        Coverage            = $coverage
    }
}
