function Get-MtCisAssignedAdministratorScope {
    <#
    .SYNOPSIS
        Returns the administrative roles and role holders that the CIS v8 Conditional Access checks for administrators cover.

    .DESCRIPTION
        CIS Microsoft 365 Foundations v8.0.0 (5.2.2.4 and 5.2.2.5) no longer lists a fixed set of roles. Every built-in role
        with a tenant-wide active or eligible assignment must be included under Directory roles, and the holders of a custom
        role, or of a role assigned at an administrative unit or object scope, must be included as users or groups.

        Assignments come from Get-MtDirectoryRoleAssignment (active, and PIM-eligible when the tenant has Microsoft Entra ID
        P2 or Governance). Assignments to service principals and agent identities are ignored, because Conditional Access
        policies that target users do not apply to them. The directory synchronization roles are ignored too.

    .EXAMPLE
        $scope = Get-MtCisAssignedAdministratorScope
        $scope.RoleIds

        Returns the template IDs of the built-in roles that have a tenant-wide assignment.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
        RoleIds, RoleNames (role ID to display name), Principals (Id, Type, Name, Role) and EligibleChecked.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    # Directory Synchronization Accounts and On Premises Directory Sync Account: CIS expects them to be left out.
    $syncRoleIds = @('d29b2b05-8046-44ba-8758-1e26182fcf32', 'a92aed5d-d78a-4d16-b381-09adb37eb3b0')
    $userTypes = @('#microsoft.graph.user', '#microsoft.graph.group')

    $definitions = @{}
    foreach ($definition in @(Invoke-MtGraphRequest -RelativeUri 'roleManagement/directory/roleDefinitions' -ApiVersion v1.0)) {
        if (-not $definition) { continue }
        $definitions[[string]$definition.id] = $definition
        if ($definition.templateId) { $definitions[[string]$definition.templateId] = $definition }
    }

    $assignments = Get-MtDirectoryRoleAssignment -ExpandPrincipal
    $roleIds = [System.Collections.Generic.List[string]]::new()
    $roleNames = @{}
    $principals = [System.Collections.Generic.List[object]]::new()
    $seenPrincipals = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($assignment in @($assignments.Assignments)) {
        if (-not $assignment) { continue }
        $roleId = [string]$assignment.roleDefinitionId
        if ($syncRoleIds -contains $roleId) { continue }
        if ($userTypes -notcontains [string]$assignment.principal.'@odata.type') { continue }

        $definition = $definitions[$roleId]
        $roleName = if ($definition.displayName) { [string]$definition.displayName } else { $roleId }
        if ($definition.isBuiltIn -eq $true -and $assignment.directoryScopeId -eq '/') {
            if (-not $roleIds.Contains($roleId)) {
                $roleIds.Add($roleId)
                $roleNames[$roleId] = $roleName
            }
            continue
        }

        $principalId = [string]$assignment.principalId
        if (-not $seenPrincipals.Add("$principalId|$roleId")) { continue }
        $principalName = @($assignment.principal.userPrincipalName, $assignment.principal.displayName, $principalId) | Where-Object { $_ } | Select-Object -First 1
        $principals.Add([pscustomobject]@{
                Id   = $principalId
                Type = [string]$assignment.principal.'@odata.type'
                Name = [string]$principalName
                Role = $roleName
            })
    }

    [pscustomobject]@{
        RoleIds         = $roleIds.ToArray()
        RoleNames       = $roleNames
        Principals      = $principals.ToArray()
        EligibleChecked = [bool]$assignments.EligibleChecked
    }
}
