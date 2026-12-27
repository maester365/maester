function Get-MtGraphScope {
    <#
    .Synopsis
    Returns the list of Graph scopes required to run Maester.

    .Description
    Use this cmdlet to connect to Microsoft Graph using Connect-MgGraph.

    .Example
    Connect-MgGraph -Scopes (Get-MtGraphScope)

    Connects to Microsoft Graph with the required scopes to run Maester.

    .Example
    Connect-MgGraph -Scopes (Get-MtGraphScope -SendMail)

    Connects to Microsoft Graph with the required scopes to run Maester and send email.

    .Example
    Connect-MgGraph -Scopes (Get-MtGraphScope -SendTeamsMessage)

    Connects to Microsoft Graph with the required scopes to run Maester and send messages to a Teams Channel.

    .Example
    Connect-MgGraph -Scopes (Get-MtGraphScope -PrivilegedScopes)

    Connects to Microsoft Graph with the required scopes to run Maester for all tests, including those requiring read write APIs.

    .Example
    Connect-MgGraph -Scopes (Get-MtGraphScope -IncludePreview)

    Connects to Microsoft Graph with the additional scopes required by preview tests.

    .Example
    Connect-MgGraph -Scopes (Get-MtGraphScope -Backup)

    Connects to Microsoft Graph with the scopes required to run Maester and the read permissions that Maester Backup
    (Backup-MtTenant) needs to read every enabled type of the backup catalogue, the large data sets of the directory
    tier (Backup-MtTenant -All) included: User.Read.All, Group.Read.All, Member.Read.Hidden,
    Application.Read.All, Device.Read.All and DelegatedPermissionGrant.Read.All.

    .Example
    Connect-MgGraph -Scopes (Get-MtGraphScope -Restore)

    Connects to Microsoft Graph with the scopes required to run Maester and the write permissions that a Maester Backup
    restore (Invoke-MtRestore) needs for the types that have a restore recipe, such as
    Policy.ReadWrite.ConditionalAccess and Group.ReadWrite.All. Use it only for the session that restores.

    .LINK
    https://maester.dev/docs/commands/Get-MtGraphScope
    #>

    [CmdletBinding()]
    param(
        # If specified, the cmdlet will include the scope to send email (Mail.Send).
        [Parameter(Mandatory = $false)]
        [switch] $SendMail,
        # If specified, the cmdlet will include the scope to send Teams Channel Messages (ChannelMessage.Send).
        [Parameter(Mandatory = $false)]
        [switch] $SendTeamsMessage,
        # If specified, the cmdlet will include the scope for read write endpoints.
        [Parameter(Mandatory = $false)]
        [switch] $Privileged,
        # If specified, the cmdlet will include scopes required by preview tests.
        [Parameter(Mandatory = $false)]
        [switch] $IncludePreview,
        # If specified, the cmdlet will include the read permissions that Maester Backup needs: the permissions of every
        # enabled Microsoft Graph type of the backup catalogue (Get-MtBackupCatalogue), the directory tier's large data sets
        # (users, groups, service principals...) included. Only read permissions are added.
        [Parameter(Mandatory = $false)]
        [switch] $Backup,
        # If specified, the cmdlet will include the permissions that a Maester Backup restore (New-MtRestorePlan,
        # Invoke-MtRestore) needs: the permissions of every restore recipe, which include write permissions. Never part of
        # the default scopes; ask for them only in the session that restores.
        [Parameter(Mandatory = $false)]
        [switch] $Restore
    )

    # Any changes made to these permission scopes should be reflected in the documentation.
    # /maester/website/docs/sections/permissions.md
    # - Use alphabetical sort order.
    # NOTE: We should only include read-only permissions in the default scopes.
    # Other permissions should be opted-in by the user with switches like -SendMail.

    # Default read-only scopes required for Maester.
    $scopes = @( #IMPORTANT: Read note above before adding any new scopes.
        'AccessReview.Read.All'
        'AuditLog.Read.All'
        'DeviceManagementApps.Read.All'
        'DeviceManagementConfiguration.Read.All'
        'DeviceManagementManagedDevices.Read.All'
        'DeviceManagementRBAC.Read.All'
        'DeviceManagementServiceConfig.Read.All'
        'Directory.Read.All'
        'DirectoryRecommendations.Read.All'
        'EntitlementManagement.Read.All'
        'IdentityRiskEvent.Read.All'
        'NetworkAccess.Read.All'
        'OnPremDirectorySynchronization.Read.All'
        'OrgSettings-AppsAndServices.Read.All'
        'OrgSettings-Forms.Read.All'
        'Policy.Read.All'
        'Policy.Read.ConditionalAccess'
        'Reports.Read.All'
        'ReportSettings.Read.All'
        'RoleEligibilitySchedule.Read.Directory'
        'RoleManagement.Read.All'
        'RoleManagementAlert.Read.Directory'
        'SecurityIdentitiesSensors.Read.All'
        'SecurityIdentitiesHealth.Read.All'
        'SharePointTenantSettings.Read.All'
        'ThreatHunting.Read.All'
        'UserAuthenticationMethod.Read.All'
    )

    # Any changes made to these permission scopes should be reflected in the documentation.
    # /maester/website/docs/sections/privilegedPermissions.md
    $privilegedScopes = @(
        'ReportSettings.ReadWrite.All'
    )

    $previewScopes = @(
        'AgentIdentity.Read.All'
        'AgentIdentityBlueprint.Read.All'
        'AgentIdentityBlueprintPrincipal.Read.All'
        'Application.Read.All'
        'ConfigurationMonitoring.Read.All'
        'CrossTenantInformation.ReadBasic.All'
        'IdentityRiskyAgent.Read.All'
        'IdentityRiskyServicePrincipal.Read.All'
        'IdentityRiskyUser.Read.All'
        'PrivilegedEligibilitySchedule.Read.AzureADGroup'
        'RemoteTenantGroups.Read.All'
        'RoleManagementPolicy.Read.AzureADGroup'
        'SecurityEvents.Read.All'
        'TenantGovernance-RelatedTenant.Read.All'
        'TenantGovernance-Relationship.Read.All'
    )

    if ($IncludePreview) {
        Write-Verbose -Message 'Adding preview scopes.'
        $scopes = @($previewScopes + $scopes)
    }

    if ($Privileged) {
        Write-Verbose -Message "Adding Privileged scopes."
        $privilegedScopes | ForEach-Object { `
            $scopes += $_
        }
    }

    if ($Backup) {
        Write-Verbose -Message 'Adding the read permissions of the enabled Microsoft Graph types of the backup catalogue.'
        # The catalogue lists read permissions only. The filter is a guard: a permission that could change data
        # (ReadWrite, or anything that is not *.Read / *.Read.* / *.ReadBasic.*) is never requested for a backup.
        $backupScopes = @(Get-MtBackupCatalogue |
                Where-Object { $_.enabled -eq $true -and $_.source.kind -eq 'graph' } |
                ForEach-Object { $_.permissions } |
                Where-Object { $_ -and $_ -notmatch 'ReadWrite' -and $_ -match '^[\w-]+\.Read(Basic)?(\.[\w-]+)*$' } |
                Sort-Object -Unique)
        foreach ($backupScope in $backupScopes) {
            if ($scopes -notcontains $backupScope) {
                $scopes += $backupScope
            }
        }
    }

    if ($Restore) {
        Write-Verbose -Message 'Adding the permissions of the Maester Backup restore recipes.'
        foreach ($restoreScope in @(Get-MtRestoreRecipePermission)) {
            if ($scopes -notcontains $restoreScope) {
                $scopes += $restoreScope
            }
        }
    }

    if ($SendMail) {
        Write-Verbose -Message "Adding SendMail scope."
        $scopes += 'Mail.Send'
    }

    if ($SendTeamsMessage) {
        Write-Verbose -Message "Adding SendTeamsMessage scope."
        $scopes += 'ChannelMessage.Send'
    }

    return $scopes
}
