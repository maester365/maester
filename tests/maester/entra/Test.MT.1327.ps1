function Test-MtScopedAppRole {
    <#
    .SYNOPSIS
    Roles limited to one application should not give control of a privileged application.

    .DESCRIPTION
    Checks active and eligible Microsoft Entra role assignments on app registrations and enterprise
    applications against Microsoft Graph application permissions and tenant-wide privileged roles.

    .EXAMPLE
    Invoke-MtTest -Id MT.1327

    .LINK
    https://maester.dev/docs/tests/MT.1327
    #>
    [MaesterTest(
        Id                 = 'MT.1327',
        Title              = 'Roles limited to one application should not give control of a privileged application.',
        Product            = 'entra',
        Feature            = 'roles',
        Area               = 'privileged-access',
        ResourceType       = 'DirectoryRole',
        Severity           = 'Medium',
        UserImpact         = 'Low',
        ImplementationCost = 'Low',
        Mitre              = ('T1098.001', 'T1098.003', 'T1078.004'),
        Control            = 'nist-800-53-r5:AC-6',
        Service            = 'Graph',
        Author             = 'julien-ly'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $passed = 'Well done. No role limited to one application gives control of a privileged application.'
    $rows = [System.Collections.Generic.List[string]]::new()
    $unknown = [System.Collections.Generic.List[string]]::new()
    $denied = $false
    $accessDenied = {
        param($Record)
        foreach ($exception in $Record.Exception, $Record.Exception.InnerException) {
            foreach ($code in $exception.Response.StatusCode, $exception.StatusCode) {
                if ("$code" -in '401', '403', 'Unauthorized', 'Forbidden') { return $true }
            }
        }
        return $false
    }
    try {
        $inventory = Get-MtDirectoryRoleAssignment -Select id, principalId, roleDefinitionId, directoryScopeId -ExpandPrincipal -ErrorAction Stop
        $scoped = @($inventory.Assignments | Where-Object { $_.directoryScopeId -match '^/[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$' })
        if (!$scoped.Count) {
            Add-MtTestResultDetail -Result $passed
            return $true
        }

        $tenantRoles = @($inventory.Assignments | Where-Object directoryScopeId -EQ '/')
        $roles = @{}
        foreach ($role in Invoke-MtGraphRequest -RelativeUri 'roleManagement/directory/roleDefinitions' -ErrorAction Stop) {
            $roles[$role.id] = $role
        }
    } catch {
        if (!(& $accessDenied $_)) { throw 'Could not read directory roles or assignments.' }
        Add-MtTestResultDetail -SkippedBecause NotAuthorized
        return $null
    }

    $permissions = @{}
    foreach ($permission in Get-MtHighRiskGraphPermission) {
        if ($permission.Type -eq 'Application') { $permissions[$permission.Id] = $permission.Name }
    }
    $action = '^microsoft\.directory/(applications(?:\.myOrganization)?|servicePrincipals)/(credentials/update|owners/update|allProperties/(update|allTasks))$'

    foreach ($assignment in $scoped) {
        $id = $assignment.directoryScopeId.Substring(1)
        $role = $roles[$assignment.roleDefinitionId]
        if (!$role.rolePermissions) {
            $unknown.Add("Role $($assignment.roleDefinitionId) on object $id")
            continue
        }
        # A scalar -match returns a Boolean and loses the single action of a custom role.
        $actions = @(@($role.rolePermissions.allowedResourceActions) -match $action)
        if (!$actions.Count) { continue }

        $target = $null
        try {
            $target = Invoke-MtGraphRequest -RelativeUri "directoryObjects/$id" -ErrorAction Stop
            $type = $target.'@odata.type'
            if (!$type -or $target.id -ne $id) { $unknown.Add("Object $id"); continue }
            if ($type -notin '#microsoft.graph.application', '#microsoft.graph.servicePrincipal') { continue }
            $enterprise = $type -eq '#microsoft.graph.servicePrincipal'
            $resource = if ($enterprise) { 'servicePrincipals' } else { 'applications' }
            if (!($actions -match "/$resource[./]")) { continue }
            if (!$target.appId -or ($enterprise -and !$target.servicePrincipalType) -or (!$enterprise -and !$target.signInAudience)) {
                $target = Invoke-MtGraphRequest -RelativeUri "$resource/$id" -ErrorAction Stop
            }
            $name = Get-MtSafeMarkdown ($target.displayName ?? $id)
            if ($target.servicePrincipalType -eq 'ManagedIdentity') { continue }
            if (!$target.appId) { $unknown.Add("Application $name"); continue }
            $filter = "appId eq '$($target.appId)'"
            if ($enterprise) {
                $sp = $target
            } else {
                if (!($actions -match '/applications/')) {
                    if (!$target.signInAudience) { $unknown.Add("Sign-in audience of $name"); continue }
                    if ($target.signInAudience -ne 'AzureADMyOrg') { continue }
                }
                # The appId is unique. Only a complete, empty collection proves there is no local principal.
                $page = Invoke-MtGraphRequest -RelativeUri 'servicePrincipals' -Filter $filter -Select id, appId, displayName, servicePrincipalType -DisablePaging -ErrorAction Stop
                if ($page.value -isnot [System.Collections.IList] -or $page.'@odata.nextLink' -or $page.value.Count -gt 1) {
                    $unknown.Add("Enterprise application for $name")
                    continue
                }
                if (!$page.value.Count) { continue }
                $sp = $page.value[0]
            }
            if (!$sp.id -or !$sp.servicePrincipalType) { $unknown.Add("Enterprise application for $name"); continue }

            # Signing in as the application takes a credential used for verification. While these are locked, a new
            # owner cannot add one either. The lock protects the enterprise application only, never its registration.
            if ($enterprise) {
                $app = Invoke-MtGraphRequest -RelativeUri 'applications' -Filter $filter -Select id, servicePrincipalLockConfiguration -ErrorAction Stop
                $lock = $app.servicePrincipalLockConfiguration
                if ($lock.isEnabled -and ($lock.allProperties -or $lock.credentialsWithUsageVerify)) { continue }
            }

            $rights = [System.Collections.Generic.List[string]]::new()
            try {
                $grants = Invoke-MtGraphRequest -RelativeUri "servicePrincipals/$($sp.id)/appRoleAssignments" -ErrorAction Stop
                foreach ($grant in $grants) {
                    if (!$permissions[$grant.appRoleId]) { continue }
                    # The permission ID alone does not identify the resource that granted it.
                    $graph = Invoke-MtGraphRequest -RelativeUri 'servicePrincipals' -Filter "appId eq '00000003-0000-0000-c000-000000000000'" -Select id -ErrorAction Stop
                    if (!$graph.id -or !$grant.resourceId) { $unknown.Add("Permission on $name"); continue }
                    if ($grant.resourceId -eq $graph.id) { $rights.Add($permissions[$grant.appRoleId]) }
                }
            } catch {
                if (!(& $accessDenied $_)) { throw }
                $denied = $true
            }

            # Stop once a grant or role proves access, even if a later read would be denied.
            $principals = @($sp.id)
            foreach ($viaGroup in $false, $true) {
                if ($rights.Count) { break }
                if ($viaGroup) {
                    if ($tenantRoles.principal.'@odata.type' -notcontains '#microsoft.graph.group') { break }
                    $principals = (Invoke-MtGraphRequest -RelativeUri "servicePrincipals/$($sp.id)/memberOf" -Select id -ErrorAction Stop).id
                }
                $held = @($tenantRoles | Where-Object principalId -In $principals)
                if (!$held.Count) { continue }
                # The v1.0 definitions can lack a classification. Share the cached beta list with CIS.M365.5.3.1.
                $privilegedRoles = Invoke-MtGraphRequest -RelativeUri 'roleManagement/directory/roleDefinitions' -ApiVersion beta -Filter 'isPrivileged eq true' -ErrorAction Stop
                foreach ($privilegedRole in $privilegedRoles | Where-Object id -In $held.roleDefinitionId) {
                    $rights.Add("$($privilegedRole.displayName) (tenant-wide)")
                }
            }
            if (!$rights.Count) { continue }

            # Graph returns only the type and ID of a principal that the connection cannot read.
            # -RedactUserIdentity finds the user to hide through this link.
            $holder = @{
                '@odata.type' = $assignment.principal.'@odata.type' ?? '#microsoft.graph.user'
                id            = $assignment.principalId
                displayName   = $assignment.principal.displayName ?? $assignment.principalId
            }
            $holderLink = Get-GraphObjectMarkdown -GraphObjects $holder -AsPlainTextLink
            if ($holder.'@odata.type' -eq '#microsoft.graph.group') { $holderLink += ' (group)' }
            $roleName = Get-MtSafeMarkdown $role.displayName
            $access = Get-MtSafeMarkdown (($rights | Sort-Object -Unique) -join ', ')
            if ($enterprise -and !$app.id) {
                # An application from another tenant has its registration, and so its lock, in that tenant.
                $unknown.Add("App registration for $name, so its property lock is unknown. $holderLink has $roleName ($($assignment.AssignmentType)) on this application, which has $access.")
                continue
            }
            $rows.Add("| $holderLink | $roleName | $($assignment.AssignmentType) | $name | $access |")
        } catch {
            if (Test-MtGraphNotFoundError -ErrorRecord $_) {
                # A role assignment can outlive its application, and nobody can change a deleted application.
                if ($target) { $unknown.Add("Object $id or its enterprise application") }
            }
            elseif (& $accessDenied $_) { $denied = $true }
            else { throw "Could not read the application or its permissions for object $id." }
        }
    }

    $notes = ''
    if ($unknown.Count) { $notes += "`n`nMaester could not verify the following items.`n`n- " + (($unknown | Sort-Object -Unique) -join "`n- ") }
    if ($denied) { $notes += "`n`nMicrosoft Graph denied access to some data." }
    if ($rows.Count) {
        $message = 'At least one role limited to a single application gives control of a privileged application. Its holder can add a credential or an owner, sign in as the application, and use its permissions.'
        $table = "`n`n| Principal | Role | Assignment | Application | Privileged access |`n|---|---|---|---|---|`n" + ($rows -join "`n")
        Add-MtTestResultDetail -Result ($message + $table + $notes)
        return $false
    }
    if ($denied) {
        Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result $notes
        return $null
    }
    if ($unknown.Count) {
        Add-MtTestResultDetail -Investigate -Result $notes
        return $null
    }
    Add-MtTestResultDetail -Result "$passed Limiting roles to individual applications is good practice."
    return $true
}
