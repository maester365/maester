function Get-MtIndirectPrivilegedUser {
    <#
    .SYNOPSIS
    Returns the users who hold no privileged directory role but can obtain one: indirectly privileged users.

    .DESCRIPTION
    A user is indirectly privileged when they can take control of something that is privileged and use it to become
    Global Administrator, without holding a privileged role themselves. Four paths are read:

    - AppOwner: owner of the app registration or enterprise application of a privileged application. An owner can
      add a secret and sign in as the application, where the owner's own MFA and Conditional Access do not apply.
    - ScopedAppRole: a role limited to a privileged application (Application Administrator, Cloud Application
      Administrator or a custom role) that can update its credentials or owners. MT.1327 reports these assignments.
    - GroupOwner: owner of a role-assignable group that holds a privileged role. An owner can add themselves.
    - EligibleGroupMember: eligible member or owner of such a group through PIM for Groups. Eligibility is read
      only when the connection can read it (PrivilegedEligibilitySchedule.Read.AzureADGroup); otherwise
      EligibleGroupsChecked is false.

    An application is privileged when its service principal has a Microsoft Graph application permission from
    Get-MtHighRiskGraphPermission (the list MT.1050 and MT.1051 use), or a privileged directory role for the whole
    tenant, directly or through a role-assignable group. A role is privileged when Microsoft Entra marks its
    definition isPrivileged, as Get-MtPrivilegedRoleUser reads it. Managed identities are skipped: nobody can add
    a credential to one. An app instance property lock on credentials used for verification blocks the enterprise
    application path only, so owners of a locked enterprise application are skipped, while owners of its
    registration are not.

    Users who already hold a privileged role, directly or through a role-assignable group, are left out: they are
    privileged, not indirectly privileged. So are the emergency access accounts passed in. Groups that own an
    application or hold a scoped role pass the path to their direct members.

    Everything is read through the Graph cache, with permissions Maester already requests.

    The result has Users, a hashtable from user object ID to an object with Id, DisplayName, UserPrincipalName,
    Paths and Summary (one line per path for a report). Each path has Kind, Via (the application or group), ViaId,
    Grants (the permissions or roles it leads to), Steps (each hop from the user to Target, in order), Target and Fix
    (how to close it), so a report can draw the path step by step. Via, Steps, Fix and Summary hold application and group
    names as the tenant has them: pass them through Get-MtSafeMarkdown before putting them in a report. The result also has PathsChecked; Complete, which is
    false when a read was denied or an object could not be read, so users may be missing; and
    EligibleGroupsChecked.

    .EXAMPLE
    $indirect = Get-MtIndirectPrivilegedUser -EmergencyAccessAccounts $EmergencyAccessAccounts
    $indirect.Users.Values | Select-Object UserPrincipalName, Summary

    Lists the indirectly privileged users and how each one can obtain a privileged role.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # Emergency access accounts to leave out: the entries of the EmergencyAccessAccounts setting.
        [Parameter()] [AllowNull()] [AllowEmptyCollection()] [object[]] $EmergencyAccessAccounts = @()
    )

    $userType = '#microsoft.graph.user'
    $groupType = '#microsoft.graph.group'
    $complete = $true
    $eligibleGroupsChecked = $true
    $paths = @{}
    $seenPath = @{}

    # Adds a path for one principal; a group passes it to its direct members.
    $addPath = {
        param($Principal, [string]$Kind, [string]$Via, [string]$ViaId, [string[]]$Grants, [string[]]$Steps, [string]$Fix)
        $users = @()
        switch ([string]$Principal.'@odata.type') {
            $userType { $users = @($Principal) }
            $groupType {
                try {
                    $users = @(Get-MtGroupMember -GroupId $Principal.id | Where-Object { $_.'@odata.type' -eq $userType })
                } catch {
                    Write-Verbose "Could not read the members of a group: $($_.Exception.Message)"
                    Set-Variable -Name complete -Value $false -Scope 1
                }
            }
        }
        foreach ($user in $users) {
            if (-not $user.id) { continue }
            $key = "$($user.id)|$Kind|$ViaId"
            if ($seenPath.ContainsKey($key)) { continue }
            $seenPath[$key] = $true
            if (-not $paths.ContainsKey([string]$user.id)) { $paths[[string]$user.id] = [System.Collections.Generic.List[object]]::new() }
            $paths[[string]$user.id].Add([pscustomobject]@{ Kind = $Kind; Via = $Via; ViaId = $ViaId; Grants = @($Grants | Sort-Object -Unique); Steps = @($Steps); Target = 'Global Administrator'; Fix = $Fix })
        }
    }

    # Privileged roles and who holds them for the whole tenant.
    $privilegedRoleName = @{}
    foreach ($role in @(Invoke-MtGraphRequest -RelativeUri 'roleManagement/directory/roleDefinitions' -ApiVersion beta -Filter 'isPrivileged eq true')) {
        $privilegedRoleName[[string]$role.id] = [string]$role.displayName
    }
    $allRoles = @{}
    foreach ($role in @(Invoke-MtGraphRequest -RelativeUri 'roleManagement/directory/roleDefinitions')) { $allRoles[[string]$role.id] = $role }
    $assignments = @((Get-MtDirectoryRoleAssignment -ExpandPrincipal).Assignments)

    $directUserIds = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $rolesOfPrincipal = @{}
    $privilegedGroups = @{}
    foreach ($assignment in $assignments) {
        if ($assignment.directoryScopeId -ne '/' -or -not $privilegedRoleName.ContainsKey([string]$assignment.roleDefinitionId)) { continue }
        $principalId = [string]$assignment.principalId
        $roleName = $privilegedRoleName[[string]$assignment.roleDefinitionId]
        if (-not $rolesOfPrincipal.ContainsKey($principalId)) { $rolesOfPrincipal[$principalId] = [System.Collections.Generic.List[string]]::new() }
        $rolesOfPrincipal[$principalId].Add($roleName)
        switch ([string]$assignment.principal.'@odata.type') {
            $userType { $null = $directUserIds.Add($principalId) }
            $groupType {
                if (-not $privilegedGroups.ContainsKey($principalId)) {
                    $privilegedGroups[$principalId] = [pscustomobject]@{ Group = $assignment.principal; Roles = [System.Collections.Generic.List[string]]::new() }
                }
                $privilegedGroups[$principalId].Roles.Add($roleName)
            }
        }
    }

    # Members of role-assignable groups that hold a privileged role hold it directly. Role-assignable groups can't be nested.
    $groupMemberIds = @{}
    foreach ($groupId in @($privilegedGroups.Keys)) {
        try {
            $members = @(Get-MtGroupMember -GroupId $groupId | Where-Object { $_ })
        } catch {
            Write-Verbose "Could not read the members of a role-assignable group: $($_.Exception.Message)"
            $complete = $false
            $members = @()
        }
        $groupMemberIds[$groupId] = @($members | ForEach-Object { [string]$_.id })
        foreach ($member in $members) {
            if ($member.'@odata.type' -eq $userType) { $null = $directUserIds.Add([string]$member.id) }
            # A service principal in the group holds its roles too. Graph v1.0 leaves service principals out of a
            # group's members, so they are also found through memberOf below.
            foreach ($roleName in $privilegedGroups[$groupId].Roles) {
                if (-not $rolesOfPrincipal.ContainsKey([string]$member.id)) { $rolesOfPrincipal[[string]$member.id] = [System.Collections.Generic.List[string]]::new() }
                $rolesOfPrincipal[[string]$member.id].Add($roleName)
            }
        }
    }

    # Privileged applications: a high-risk Graph application permission, or a privileged role for the whole tenant.
    $highRisk = @{}
    foreach ($permission in @(Get-MtHighRiskGraphPermission | Where-Object Type -EQ 'Application')) { $highRisk[[string]$permission.Id] = $permission.Name }
    $graphSp = @(Invoke-MtGraphRequest -RelativeUri 'servicePrincipals' -Filter "appId eq '00000003-0000-0000-c000-000000000000'" -Select id)[0]
    $servicePrincipals = @(Invoke-MtGraphRequest -RelativeUri 'servicePrincipals' | Where-Object { $_.id -and $_.servicePrincipalType -ne 'ManagedIdentity' })
    $grantsBySp = @{}
    if ($servicePrincipals.Count -gt 0) {
        # The same requests MT.1050 and MT.1051 send, so they come from the cache.
        $uris = @($servicePrincipals | ForEach-Object { "servicePrincipals/$($_.id)/appRoleAssignments" })
        foreach ($grant in @(Invoke-MtGraphRequest -RelativeUri $uris)) {
            if ($null -eq $grant -or -not $highRisk.ContainsKey([string]$grant.appRoleId)) { continue }
            if ($graphSp -and $grant.resourceId -and $grant.resourceId -ne $graphSp.id) { continue }
            $spId = [string]$grant.principalId
            if (-not $grantsBySp.ContainsKey($spId)) { $grantsBySp[$spId] = [System.Collections.Generic.List[string]]::new() }
            $grantsBySp[$spId].Add($highRisk[[string]$grant.appRoleId])
        }
    }

    $privilegedApps = [System.Collections.Generic.List[object]]::new()
    foreach ($sp in $servicePrincipals) {
        $spId = [string]$sp.id
        $grants = [System.Collections.Generic.List[string]]::new()
        foreach ($name in @($grantsBySp[$spId])) { if ($name) { $grants.Add($name) } }
        foreach ($name in @($rolesOfPrincipal[$spId])) { if ($name) { $grants.Add("$name (role)") } }
        if ($grants.Count -eq 0 -and $privilegedGroups.Count -gt 0) {
            # Service principals are not in a group's v1.0 member list, so read the groups this one is in.
            try {
                foreach ($membership in @(Invoke-MtGraphRequest -RelativeUri "servicePrincipals/$spId/memberOf" -Select id)) {
                    if ($membership -and $privilegedGroups.ContainsKey([string]$membership.id)) {
                        foreach ($name in $privilegedGroups[[string]$membership.id].Roles) { $grants.Add("$name (role)") }
                    }
                }
            } catch {
                if (-not (Test-MtGraphNotFoundError -ErrorRecord $_)) {
                    Write-Verbose "Could not read the groups of a service principal: $($_.Exception.Message)"
                    $complete = $false
                }
            }
        }
        if ($grants.Count -gt 0) {
            $privilegedApps.Add([pscustomobject]@{ ServicePrincipal = $sp; Grants = @($grants | Sort-Object -Unique) })
        }
    }

    # Who controls each privileged application: owners and roles limited to it.
    $credentialAction = '^microsoft\.directory/(applications(?:\.myOrganization)?|servicePrincipals)/(credentials/update|owners/update|allProperties/(update|allTasks))$'
    $scopedAssignments = @($assignments | Where-Object { $_.directoryScopeId -match '^/[0-9a-fA-F-]{36}$' })
    foreach ($app in $privilegedApps) {
        $sp = $app.ServicePrincipal
        $name = if ($sp.displayName) { [string]$sp.displayName } else { [string]$sp.appId }
        $registration = $null
        try {
            $registration = @(Invoke-MtGraphRequest -RelativeUri 'applications' -Filter "appId eq '$($sp.appId)'" -Select id, displayName, servicePrincipalLockConfiguration)[0]
        } catch {
            Write-Verbose "Could not read the registration of an application: $($_.Exception.Message)"
            $complete = $false
        }
        $lock = $registration.servicePrincipalLockConfiguration
        $spLocked = [bool]($lock.isEnabled -and ($lock.allProperties -or $lock.credentialsWithUsageVerify))

        # A registration from another tenant has its owners there, so only the enterprise application is read.
        $targets = @()
        if (-not $spLocked) { $targets += [pscustomobject]@{ Uri = "servicePrincipals/$($sp.id)/owners"; Id = [string]$sp.id; Resource = 'servicePrincipals' } }
        if ($registration.id) { $targets += [pscustomobject]@{ Uri = "applications/$($registration.id)/owners"; Id = [string]$registration.id; Resource = 'applications' } }

        foreach ($target in $targets) {
            try {
                foreach ($owner in @(Invoke-MtGraphRequest -RelativeUri $target.Uri)) {
                    if ($owner) {
                        $what = if ($target.Resource -eq 'applications') { 'app registration' } else { 'enterprise application' }
                        $steps = @("Owner of the $what $name", "Adds a secret and signs in as $name", "$name has $($app.Grants -join ', ')", 'Global Administrator')
                        & $addPath $owner 'AppOwner' $name ([string]$sp.id) $app.Grants $steps "Reduce the permissions of $name if it doesn't need them, or remove the user as an owner. If they must stay an owner, treat them as an administrator."
                    }
                }
            } catch {
                if (-not (Test-MtGraphNotFoundError -ErrorRecord $_)) {
                    Write-Verbose "Could not read the owners of an application: $($_.Exception.Message)"
                    $complete = $false
                }
            }
            foreach ($assignment in $scopedAssignments | Where-Object { $_.directoryScopeId -eq "/$($target.Id)" }) {
                $role = $allRoles[[string]$assignment.roleDefinitionId]
                if (-not $role.rolePermissions) { $complete = $false; continue }
                $actions = @(@($role.rolePermissions.allowedResourceActions) -match $credentialAction)
                if (-not ($actions -match "/$($target.Resource)[./]")) { continue }
                if ($assignment.principal) {
                    $roleLabel = "$($role.displayName) ($($assignment.AssignmentType))"
                    $steps = @("$roleLabel on $name only", "Adds a secret or an owner to $name and signs in as it", "$name has $($app.Grants -join ', ')", 'Global Administrator')
                    & $addPath $assignment.principal 'ScopedAppRole' $name ([string]$sp.id) @($app.Grants + $roleLabel) $steps "Reduce the permissions of $name if it doesn't need them, or remove the $($role.displayName) assignment. If the user needs it, treat them as an administrator."
                }
            }
        }
    }

    # Owners of role-assignable groups that hold a privileged role, and eligible members and owners through PIM for Groups.
    foreach ($groupId in @($privilegedGroups.Keys)) {
        $group = $privilegedGroups[$groupId]
        $groupName = if ($group.Group.displayName) { [string]$group.Group.displayName } else { $groupId }
        $roles = @($group.Roles | Sort-Object -Unique)
        try {
            foreach ($owner in @(Invoke-MtGraphRequest -RelativeUri "groups/$groupId/owners")) {
                if ($owner) {
                    $steps = @("Owner of the role-assignable group $groupName", "Adds themselves to $groupName", "$groupName holds $($roles -join ', ')", 'Global Administrator')
                    & $addPath $owner 'GroupOwner' $groupName $groupId $roles $steps "Remove the user as an owner of $groupName. Manage its membership with PIM for Groups or an access package with approval instead."
                }
            }
        } catch {
            if (-not (Test-MtGraphNotFoundError -ErrorRecord $_)) {
                Write-Verbose "Could not read the owners of a role-assignable group: $($_.Exception.Message)"
                $complete = $false
            }
        }
        if (-not $eligibleGroupsChecked) { continue }
        try {
            $eligible = @(Invoke-MtGraphRequest -RelativeUri 'identityGovernance/privilegedAccess/group/eligibilityScheduleInstances' -Filter "groupId eq '$groupId'")
            foreach ($instance in $eligible) {
                if (-not $instance.principalId) { continue }
                $principal = [pscustomobject]@{ '@odata.type' = $userType; id = [string]$instance.principalId }
                if ($instance.principal.'@odata.type') { $principal = $instance.principal }
                $steps = @("Eligible $($instance.accessId) of $groupName in PIM for Groups", "Activates the $($instance.accessId)ship", "$groupName holds $($roles -join ', ')", 'Global Administrator')
                & $addPath $principal 'EligibleGroupMember' $groupName $groupId @($roles + "eligible $($instance.accessId)") $steps "Remove the eligibility if the user doesn't need it. If they do, treat them as an administrator and require approval to activate it."
            }
        } catch {
            # PIM for Groups needs a preview permission and Microsoft Entra ID P2 or Governance.
            Write-Verbose "Could not read PIM for Groups eligibility: $($_.Exception.Message)"
            $eligibleGroupsChecked = $false
        }
    }

    # Leave out users who hold a privileged role and the emergency access accounts.
    $excluded = [System.Collections.Generic.HashSet[string]]::new($directUserIds, [StringComparer]::OrdinalIgnoreCase)
    if (@($EmergencyAccessAccounts | Where-Object { $_ }).Count -gt 0) {
        foreach ($id in @(Get-MtEmergencyAccessAccount -Account $EmergencyAccessAccounts | ForEach-Object ObjectId)) { $null = $excluded.Add([string]$id) }
    }
    $userIds = @($paths.Keys | Where-Object { -not $excluded.Contains($_) } | Sort-Object)

    $users = @{}
    $details = @{}
    if ($userIds.Count -gt 0) {
        foreach ($user in @(Invoke-MtGraphRequest -RelativeUri 'users' -UniqueId $userIds -Select id, displayName, userPrincipalName)) {
            if ($user.id) { $details[[string]$user.id] = $user }
        }
    }
    $label = @{ AppOwner = 'Owner of'; ScopedAppRole = 'Role limited to'; GroupOwner = 'Owner of group'; EligibleGroupMember = 'Eligible in group' }
    foreach ($id in $userIds) {
        # A user Graph did not return (deleted since) can't use the path.
        if (-not $details.ContainsKey($id)) { continue }
        $userPaths = @($paths[$id] | Sort-Object Kind, Via)
        $users[$id] = [pscustomobject]@{
            Id                = $id
            DisplayName       = $details[$id].displayName
            UserPrincipalName = $details[$id].userPrincipalName
            Paths             = $userPaths
            Summary           = @($userPaths | ForEach-Object { "$($label[$_.Kind]) $($_.Via) ($($_.Grants -join ', '))" }) -join '; '
        }
    }

    [pscustomobject]@{
        # The paths this function reads, for a report to say what it covers.
        PathsChecked          = @('AppOwner', 'ScopedAppRole', 'GroupOwner', 'EligibleGroupMember')
        Users                 = $users
        Complete              = $complete
        EligibleGroupsChecked = $eligibleGroupsChecked
    }
}
