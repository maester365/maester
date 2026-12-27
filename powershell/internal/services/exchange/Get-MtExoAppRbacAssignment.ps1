function Get-MtExoAppRbacAssignment {
    <#
    .SYNOPSIS
    Returns the enabled Exchange RBAC for Applications role assignments, with the permissions each role grants and its resource scope.

    .DESCRIPTION
    RBAC for Applications in Exchange Online assigns an app a role, such as Application Mail.Read, that can be limited
    to the mailboxes in a resource scope. This returns the enabled assignments made to apps. Role group assignments,
    such as the built-in delegating assignments to Organization Management, are left out by the assignee type.

    Each result has:

    - App: the App value of the assignment, which is the service principal's object ID in Microsoft Entra ID.
    - Role: the role name, for example Application Mail.Read.
    - Permissions: the permissions the role grants, from the Supported Application Roles table in Microsoft's
      RBAC for Applications documentation. Roles that are not in the table in this function map to the permission
      of the same name ('Application Mail.Read' -> 'Mail.Read').
    - Scope: the resource scope the assignment is limited to, or $null when it sets none. The first one set is
      returned, in this order: CustomResourceScope, RecipientAdministrativeUnitScope, RecipientGroupScope.

    .EXAMPLE
    Get-MtExoAppRbacAssignment | Where-Object Scope

    Returns the RBAC for Applications assignments that are limited to a resource scope.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param()

    # Exchange application roles whose permissions differ from the role name, from the Supported Application Roles
    # table in Microsoft's RBAC for Applications documentation.
    $rolePermissions = @{
        'Application MailboxFolder.Read'       = @('MailboxFolder.Read.All')
        'Application MailboxFolder.ReadWrite'  = @('MailboxFolder.ReadWrite.All')
        'Application MailboxItem.Read'         = @('MailboxItem.Read.All')
        'Application MailboxItem.ReadWrite'    = @('MailboxItem.ReadWrite.All')
        'Application MailboxItem.Export'       = @('MailboxItem.Export.All')
        'Application MailboxItem.ImportExport' = @('MailboxItem.ImportExport.All')
        'Application Mail Full Access'         = @('Mail.ReadWrite', 'Mail.Send')
        'Application Exchange Full Access'     = @('Mail.ReadWrite', 'Mail.Send', 'MailboxSettings.ReadWrite', 'Calendars.ReadWrite', 'Contacts.ReadWrite')
    }

    $assignments = @(Invoke-MtExoCommand -Command Get-ManagementRoleAssignment -Parameters @{ RoleAssigneeType = 'ServicePrincipal' } |
        Where-Object { $_.Enabled -and $_.Role -like 'Application *' })

    foreach ($assignment in $assignments) {
        $role = [string]$assignment.Role
        $permissions = if ($rolePermissions.ContainsKey($role)) {
            $rolePermissions[$role]
        } else {
            @($role -replace '^Application ', '')
        }
        $scope = @($assignment.CustomResourceScope, $assignment.RecipientAdministrativeUnitScope, $assignment.RecipientGroupScope) |
            Where-Object { $_ } | Select-Object -First 1

        [PSCustomObject]@{
            App         = [string]$assignment.App
            Role        = $role
            Permissions = @($permissions)
            Scope       = if ($scope) { [string]$scope } else { $null }
        }
    }
}
