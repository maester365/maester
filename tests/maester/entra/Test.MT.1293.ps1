function Test-MtEntraHardDeleteProtectedAction {
    <#
    .SYNOPSIS
    Checks that permanently deleting directory objects is a Conditional Access protected action.

    .DESCRIPTION
    Reads the microsoft.directory/deletedItems/delete permission and checks that it has a Conditional Access
    authentication context, and that at least one enabled Conditional Access policy targets that
    authentication context and applies to all users or to the Global Administrator role. An administrator then has to satisfy the policy, for example phishing-resistant
    multifactor authentication, before they can permanently delete a user, group or application from the
    recycle bin.

    The result is Failed when the permission has no authentication context, or when no such policy targets
    it. A policy that is off, in report-only mode or scoped to selected users or groups is listed but does
    not count. Only Global Administrators are checked: other admin roles and excluded users or groups are not.

    .EXAMPLE
    Invoke-Maester -TestId MT.1293

    .LINK
    https://maester.dev/docs/tests/MT.1293
    #>
    [MaesterTest(
        Id = 'MT.1293',
        Title = 'Permanent deletion of directory objects should be a Conditional Access protected action.',
        Product = 'entra',
        Feature = 'roles',
        Area = 'data-protection',
        ResourceType = 'Tenant',
        Severity = 'Medium',
        UserImpact = 'Low',
        ImplementationCost = 'Medium',
        Mitre = 'T1485',
        Service = 'Graph',
        License = 'AAD_PREMIUM',
        Author = 'merill'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    # The resource action for the microsoft.directory/deletedItems/delete permission.
    $Action = Invoke-MtGraphRequest -ApiVersion 'beta' `
        -RelativeUri 'roleManagement/directory/resourceNamespaces/microsoft.directory/resourceActions/microsoft.directory-deletedItems-delete-delete' `
        -Select @('id', 'name', 'authenticationContextId', 'isAuthenticationContextSettable') -ErrorAction Stop
    $ContextId = [string]$Action.authenticationContextId

    if ([string]::IsNullOrWhiteSpace($ContextId)) {
        Add-MtTestResultDetail -Result (
            'Permanent deletion of directory objects (microsoft.directory/deletedItems/delete) is not a ' +
            'protected action: no Conditional Access authentication context is assigned to it.'
        )
        return $false
    }

    $GlobalAdministratorRoleId = '62e90394-69f5-4237-9190-012177145e10'
    $Policies = @(Get-MtConditionalAccessPolicy | Where-Object {
            $ContextId -in @($_.conditions.applications.includeAuthenticationContextClassReferences)
        })

    # A policy protects the action only when it is on and applies to the administrators who can permanently
    # delete objects: all users, or the Global Administrator role. A policy scoped to selected users or
    # groups, or one that excludes the Global Administrator role, is listed but does not count, because an
    # administrator outside it is not prompted.
    $Rows = foreach ($Policy in $Policies) {
        $Users = $Policy.conditions.users
        $Scope = if ($GlobalAdministratorRoleId -in @($Users.excludeRoles)) {
            'Excludes the Global Administrator role'
        } elseif ('All' -in @($Users.includeUsers)) {
            'All users'
        } elseif ($GlobalAdministratorRoleId -in @($Users.includeRoles)) {
            'Global Administrator role'
        } else {
            'Selected users, groups or roles'
        }
        [pscustomobject]@{
            Name     = Get-MtSafeMarkdown -Text ([string]$Policy.displayName)
            State    = [string]$Policy.state
            Scope    = $Scope
            Protects = $Policy.state -eq 'enabled' -and $Scope -in @('All users', 'Global Administrator role')
        }
    }
    $Rows = @($Rows)
    $Protecting = @($Rows | Where-Object Protects)

    $Table = ''
    if ($Rows.Count -gt 0) {
        $Table = "`n`n| Policy | State | Applies to |`n| --- | --- | --- |"
        foreach ($Row in $Rows) {
            $Table += "`n| $($Row.Name) | $($Row.State) | $($Row.Scope) |"
        }
    }

    if ($Protecting.Count -eq 0) {
        $Result = 'Permanent deletion of directory objects is assigned the authentication context ' +
            "$ContextId, but no enabled Conditional Access policy that targets it applies to all users or to the " +
            'Global Administrator role, so administrators can permanently delete objects without being prompted. ' +
            'A policy that is off or in report-only mode does not protect the action.' + $Table
        Add-MtTestResultDetail -Result $Result
        return $false
    }

    Add-MtTestResultDetail -Result (
        'Well done. Permanent deletion of directory objects is a protected action. It is assigned the ' +
        "authentication context $ContextId, and $($Protecting.Count) enabled Conditional Access policy(ies) that " +
        'target it apply to all users or to the Global Administrator role.' + $Table
    )
    return $true
}
