function Get-MtExoMailboxAppRoleAssignment {
    <#
    .SYNOPSIS
    Returns the app role assignments service principals hold on the APIs that grant mailbox access, with each role resolved to its permission name.

    .DESCRIPTION
    Apps reach mailboxes through application permissions on two APIs:

    - Microsoft Graph: mail, mailbox settings, calendar and contact permissions such as Mail.Read.
    - Office 365 Exchange Online: full_access_as_app, which gives Exchange Web Services (EWS) access to every mailbox.

    An app role ID is defined by the API the assignment points to (its resourceId), so each role is resolved on that
    API. An assignment whose role the API does not define is returned with Resolved set to $false and no Permission,
    so a check can report it instead of dropping it. Assignments on other APIs, and the default access role (an empty
    GUID), grant no mailbox access and are left out.

    Every role assigned on the two APIs, other than the default access role, is returned, not only mailbox
    permissions: a role such as User.Read.All or MailboxItem.Read.All comes back with PolicyRestrictable set to $false.
    PolicyRestrictable is $true only for the permissions an application access policy can restrict.

    Without -ServicePrincipal, the assignments are read from the two APIs (appRoleAssignedTo), which takes a few
    requests however many apps the tenant has. Microsoft Graph leaves some roles out of that list, such as
    AgentIdentity.CreateAsManager, so don't use this function to find permissions that are not mailbox permissions.

    .PARAMETER ServicePrincipal
    The service principals to read assignments for, each with Id, AppId and DisplayName. When omitted, every service principal in the tenant is read.

    .PARAMETER ApiAppId
    The appIds of the APIs to resolve roles on: Microsoft Graph, Office 365 Exchange Online, or both (the default).

    .EXAMPLE
    Get-MtExoMailboxAppRoleAssignment | Where-Object PolicyRestrictable

    Returns every assignment of a permission that an application access policy can restrict.

    .EXAMPLE
    Get-MtExoMailboxAppRoleAssignment -ServicePrincipal $servicePrincipal -ApiAppId '00000003-0000-0000-c000-000000000000'

    Returns the Microsoft Graph app role assignments of one service principal.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param(
        [Parameter()]
        [object[]] $ServicePrincipal,

        [Parameter()]
        [ValidateSet('00000003-0000-0000-c000-000000000000', '00000002-0000-0ff1-ce00-000000000000')]
        [string[]] $ApiAppId = @('00000003-0000-0000-c000-000000000000', '00000002-0000-0ff1-ce00-000000000000')
    )

    # Note: If you make any changes to these lists, please keep them in sync
    # with the markdown file Test.MT.1058.md
    # Permissions that application access policies restrict, by the appId of the API that defines them.
    $policyRestrictable = @{
        # Microsoft Graph
        '00000003-0000-0000-c000-000000000000' = @(
            'Mail.Read', 'Mail.ReadBasic', 'Mail.ReadBasic.All', 'Mail.ReadWrite', 'Mail.Send',
            'MailboxSettings.Read', 'MailboxSettings.ReadWrite',
            'Calendars.Read', 'Calendars.ReadWrite',
            'Contacts.Read', 'Contacts.ReadWrite'
        )
        # Office 365 Exchange Online: Exchange Web Services (EWS)
        '00000002-0000-0ff1-ce00-000000000000' = @('full_access_as_app')
    }

    # An app role ID is defined by the API the assignment points to (its resourceId), so it is resolved there.
    $apis = [ordered]@{}
    foreach ($appId in $ApiAppId) {
        foreach ($api in @(Invoke-MtGraphRequest -RelativeUri 'servicePrincipals' -Filter "appId eq '$appId'")) {
            $roleValues = @{}
            foreach ($appRole in @($api.AppRoles)) {
                $roleValues[[string]$appRole.Id] = $appRole.Value
            }
            $apis[[string]$api.Id] = [PSCustomObject]@{
                AppId              = $appId
                DisplayName        = $api.DisplayName
                RoleValues         = $roleValues
                PolicyRestrictable = $policyRestrictable[$appId]
            }
        }
    }

    if ($PSBoundParameters.ContainsKey('ServicePrincipal')) {
        $assignmentsByApp = @{}
        foreach ($sp in @($ServicePrincipal)) {
            if (-not $sp) { continue }
            $assignmentsByApp[[string]$sp.Id] = @(Invoke-MtGraphRequest -RelativeUri "servicePrincipals/$($sp.Id)/appRoleAssignments")
        }
    } else {
        # Reading the assignments of each app takes a request per service principal, which is minutes in a large
        # tenant. Each API lists every assignment made on it. The list can't be filtered by app role.
        $ServicePrincipal = @(Invoke-MtGraphRequest -RelativeUri 'servicePrincipals')
        $assignmentsByApp = @(foreach ($apiId in $apis.Keys) {
                Invoke-MtGraphRequest -RelativeUri "servicePrincipals/$apiId/appRoleAssignedTo" -QueryParameters @{ '$top' = '999' }
            }) | Group-Object -Property PrincipalId -AsHashTable -AsString
        if (-not $assignmentsByApp) { return }
    }

    foreach ($sp in @($ServicePrincipal)) {
        if (-not $sp) { continue }
        foreach ($assignment in @($assignmentsByApp[[string]$sp.Id])) {
            if (-not $assignment) { continue }
            $api = $apis[[string]$assignment.ResourceId]
            # Other APIs, and the default access role (empty GUID), grant no mailbox permission.
            if (-not $api -or $assignment.AppRoleId -eq [guid]::Empty) {
                continue
            }
            $roleId = [string]$assignment.AppRoleId
            $resolved = $api.RoleValues.ContainsKey($roleId)
            $permission = if ($resolved) { $api.RoleValues[$roleId] } else { $null }
            [PSCustomObject]@{
                ServicePrincipal   = $sp
                ApiAppId           = $api.AppId
                Api                = $api.DisplayName
                AppRoleId          = $roleId
                Permission         = $permission
                Resolved           = $resolved
                PolicyRestrictable = $resolved -and $permission -in $api.PolicyRestrictable
            }
        }
    }
}
