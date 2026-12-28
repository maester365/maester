function Get-MtPrincipalPrivilegedRole {
    <#
    .SYNOPSIS
    Returns the privileged directory roles held by the given principals.

    .DESCRIPTION
    Shared by the Entra ID Protection risk checks (MT.1260 to MT.1263) so the privileged-role lookup lives in one place.

    For each principal ID passed in, returns the display names of the privileged directory roles assigned to it,
    active or PIM-eligible. Eligible roles get ' (eligible)' after the name. A role counts as privileged when
    Maester's role catalog (Get-MtRoleInfo) marks it IsPrivileged, as MT.1210 does.

    A role assigned to a role-assignable group is held by the group's members, so it is also returned for each
    requested principal who is a member, with ' via group <name>' after the name. Role-assignable groups can't be
    nested, so only direct membership counts. For users, the members of each such group are read. Microsoft Graph
    v1.0 leaves service principals out of a group's members list, so with -ServicePrincipal the groups each
    requested service principal is a direct member of (memberOf) are read instead. Membership that is only
    eligible through PIM for Groups is not read: a principal who must activate the membership first is not
    returned for that group's roles.

    The scope of an assignment (directoryScopeId) is not checked, so a role scoped to an administrative unit counts
    the same as a tenant-wide one. MT.1210 treats scope the same way.

    The result has three properties: RolesByPrincipal, a hashtable from principal ID to a list of role names (only
    principals that hold a privileged role are present), EligibleChecked, which is true when PIM-eligible
    assignments were read (they need Microsoft Entra ID P2 or Governance), and GroupsChecked, which is false when
    reading role-assignable groups, their members or a service principal's group memberships failed, so roles held
    through a group may be missing. A group or service principal that is not found (404) is skipped.

    Errors reading role definitions or assignments are not caught, so the caller can report that privileged
    principals could not be identified.

    .EXAMPLE
    $privileged = Get-MtPrincipalPrivilegedRole -PrincipalId $riskyUsers.id
    $privileged.RolesByPrincipal[$user.id]

    Returns the privileged roles held by each risky user.

    .EXAMPLE
    $privileged = Get-MtPrincipalPrivilegedRole -PrincipalId $riskyServicePrincipals.id -ServicePrincipal

    Returns the privileged roles held by each risky service principal, including roles held through a group.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # Object IDs of the users or service principals to look up.
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [string[]] $PrincipalId,

        # The principals are service principals, so read the groups each one is a member of, not group members.
        [switch] $ServicePrincipal
    )

    $wanted = @{}
    foreach ($id in $PrincipalId) {
        if (-not [string]::IsNullOrWhiteSpace($id)) { $wanted[[string]$id] = $true }
    }

    $roleDefinitions = @(
        Invoke-MtGraphRequest -ApiVersion 'v1.0' `
            -RelativeUri 'roleManagement/directory/roleDefinitions' `
            -Select @('id', 'displayName')
    )
    $roleDefinitionById = @{}
    foreach ($definition in $roleDefinitions) { $roleDefinitionById[[string]$definition.id] = $definition }

    # Same properties as MT.1209 and MT.1210 so the active assignments come from the Graph cache.
    $assignmentResult = Get-MtDirectoryRoleAssignment -Select @('id', 'principalId', 'roleDefinitionId', 'directoryScopeId')

    $rolesByPrincipal = @{}
    # Privileged roles assigned to principals that were not requested: a role-assignable group among them passes
    # its roles to its members.
    $otherAssignments = [System.Collections.Generic.List[object]]::new()
    foreach ($assignment in @($assignmentResult.Assignments)) {
        $principal = [string]$assignment.principalId
        # directoryScopeId is not checked: an administrative-unit-scoped role counts as tenant-wide, as in MT.1210.
        $definition = $roleDefinitionById[[string]$assignment.roleDefinitionId]
        if ($null -eq $definition) { continue }
        # isPrivileged is not queryable on roleDefinitions; use Maester's role catalog, as MT.1210 does.
        $roleInfo = Get-MtRoleInfo -RoleName ([string]$definition.displayName -replace '\s', '')
        if ($null -eq $roleInfo -or -not $roleInfo.IsPrivileged) { continue }
        $roleName = [string]$definition.displayName
        if ($assignment.AssignmentType -eq 'Eligible') { $roleName += ' (eligible)' }
        if (-not $wanted.ContainsKey($principal)) {
            $otherAssignments.Add([pscustomobject]@{ PrincipalId = $principal; RoleName = $roleName })
            continue
        }
        if (-not $rolesByPrincipal.ContainsKey($principal)) {
            $rolesByPrincipal[$principal] = [System.Collections.Generic.List[string]]::new()
        }
        $rolesByPrincipal[$principal].Add($roleName)
    }

    $groupsChecked = $true
    if ($wanted.Count -gt 0 -and $otherAssignments.Count -gt 0) {
        try {
            # Only role-assignable groups can be assigned a role, and they can't be nested, so their direct members
            # are the ones that hold it.
            $roleAssignableGroupById = @{}
            foreach ($group in @(Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'groups' -Filter 'isAssignableToRole eq true' -Select @('id', 'displayName'))) {
                if ($null -ne $group) { $roleAssignableGroupById[[string]$group.id] = $group }
            }
            $memberIdsByGroup = @{}
            if ($ServicePrincipal -and @($otherAssignments | Where-Object { $roleAssignableGroupById.ContainsKey($_.PrincipalId) }).Count -gt 0) {
                # Microsoft Graph v1.0 leaves service principals out of a group's members list, so read the groups
                # each requested service principal is a direct member of instead.
                foreach ($id in @($wanted.Keys | Sort-Object)) {
                    try {
                        foreach ($membership in @(Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri "servicePrincipals/$id/memberOf" -Select @('id'))) {
                            if ($null -eq $membership) { continue }
                            $groupId = [string]$membership.id
                            if (-not $memberIdsByGroup.ContainsKey($groupId)) {
                                $memberIdsByGroup[$groupId] = [System.Collections.Generic.List[string]]::new()
                            }
                            $memberIdsByGroup[$groupId].Add($id)
                        }
                    } catch {
                        # A service principal that is not found (404) has no groups to read.
                        if (Test-MtGraphNotFoundError -ErrorRecord $_) { continue }
                        # One service principal that can't be read does not stop the others.
                        Write-Verbose "Could not read the group memberships of a service principal: $($_.Exception.Message)"
                        $groupsChecked = $false
                    }
                }
            }
            foreach ($groupAssignment in $otherAssignments) {
                $group = $roleAssignableGroupById[$groupAssignment.PrincipalId]
                # Not a role-assignable group: a user or service principal that was not requested.
                if ($null -eq $group) { continue }
                $groupId = [string]$group.id
                if (-not $memberIdsByGroup.ContainsKey($groupId)) {
                    $memberIdsByGroup[$groupId] = @()
                    try {
                        # With -ServicePrincipal the memberships were read above; a failed read already set GroupsChecked to false.
                        if (-not $ServicePrincipal) {
                            $memberIdsByGroup[$groupId] = @(Get-MtGroupMember -GroupId $groupId | Where-Object { $_ } | ForEach-Object { [string]$_.id })
                        }
                    } catch {
                        # One group that can't be read does not stop the others.
                        Write-Verbose "Could not read the members of a role-assignable group: $($_.Exception.Message)"
                        $groupsChecked = $false
                    }
                }
                $roleName = "$($groupAssignment.RoleName) via group $([string]$group.displayName)"
                foreach ($memberId in $memberIdsByGroup[$groupId]) {
                    if (-not $wanted.ContainsKey($memberId)) { continue }
                    if (-not $rolesByPrincipal.ContainsKey($memberId)) {
                        $rolesByPrincipal[$memberId] = [System.Collections.Generic.List[string]]::new()
                    }
                    if (-not $rolesByPrincipal[$memberId].Contains($roleName)) { $rolesByPrincipal[$memberId].Add($roleName) }
                }
            }
        } catch {
            # The direct roles are still correct, so return them and let the caller say that group roles may be missing.
            Write-Verbose "Could not read role-assignable groups: $($_.Exception.Message)"
            $groupsChecked = $false
        }
    }

    [pscustomobject]@{
        RolesByPrincipal = $rolesByPrincipal
        EligibleChecked  = [bool]$assignmentResult.EligibleChecked
        GroupsChecked    = $groupsChecked
    }
}
