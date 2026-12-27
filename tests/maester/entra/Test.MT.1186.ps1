function Test-MtHighPrivilegeServicePrincipalsForAllUsers {
    <#
    .SYNOPSIS
    Checks if any high-privilege first-party Microsoft service principals (e.g. Azure PowerShell, Azure CLI and
    Azure Developer CLI, Microsoft Graph Command Line Tools, Graph Explorer, Azure AD PowerShell, Exchange Online
    PowerShell, SharePoint Online Management Shell, Teams PowerShell, Power Platform CLI) are open to all users
    instead of requiring explicit assignment.

    .DESCRIPTION
    A small set of Microsoft first-party applications carry broad, pre-consented delegated permissions to Azure
    Resource Manager and Microsoft Graph and are commonly used to enumerate or exfiltrate tenant data once an
    attacker has a foothold on any single user account. Unlike third-party apps, these Microsoft-owned apps can
    remain available without a visible service principal in the tenant and are easy to overlook when locking down
    'Assignment required?'.

    .EXAMPLE
    Test-MtHighPrivilegeServicePrincipalsForAllUsers

    Returns true if none of the monitored high-privilege service principals can be used by any user.

    .EXAMPLE
    Test-MtHighPrivilegeServicePrincipalsForAllUsers -MonitoredAppIds '04b07795-8ddb-461a-bbee-02f9e1bf7b46' -AcceptDisabled

    Checks only Azure CLI, and accepts a disabled service principal that does not require assignment.

    .LINK
    https://maester.dev/docs/commands/Test-MtHighPrivilegeServicePrincipalsForAllUsers
    #>
    [MaesterTest(
        Id = 'MT.1186',
        Title = 'Require explicit assignment of high-privilege first-party Entra Apps.',
        Product = 'entra',
        Feature = 'applications',
        Area = 'applications',
        ResourceType = 'ServicePrincipal',
        Severity = 'Medium',
        UserImpact = 'Medium',
        ImplementationCost = 'Medium',
        Mitre = ('T1059.009', 'T1087.004', 'T1526'),
        Control = ('nist-800-53-r5:AC-3', 'nist-800-53-r5:AC-6'),
        Service = 'Graph',
        Author = 'BakkerJan'
    )]
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'This test checks multiple service principals.')]
    [OutputType([bool])]
    param(
        # Application IDs to check instead of the built-in list. An application that is not in the built-in list is
        # named after its service principal.
        [string[]] $MonitoredAppIds,

        # Accept a disabled service principal that does not require assignment, as CIS M365 5.1.5.9 does. By default it
        # needs attention, because it would be open to all users the moment it is enabled again.
        [switch] $AcceptDisabled
    )

    Write-Verbose 'Test-MtHighPrivilegeServicePrincipalsForAllUsers: Checking high-privilege first-party service principals for open assignment'

    $highPrivilegeApps = @(
        [pscustomobject]@{ AppId = '1950a258-227b-4e31-a9cf-717495945fc2'; Name = 'Microsoft Azure PowerShell'; Reason = 'Holds Directory.AccessAsUser.All and Application.ReadWrite.All - full directory and Azure Resource Manager control.' }
        [pscustomobject]@{ AppId = '04b07795-8ddb-461a-bbee-02f9e1bf7b46'; Name = 'Microsoft Azure CLI / Azure Developer CLI'; Reason = 'Used by both Azure CLI (az) and Azure Developer CLI (azd); holds Directory.AccessAsUser.All and Application.ReadWrite.All - full directory and Azure Resource Manager control.' }
        [pscustomobject]@{ AppId = '14d82eec-204b-4c2f-b7e8-296a70dab67e'; Name = 'Microsoft Graph Command Line Tools'; Reason = 'Backs Connect-MgGraph and the Microsoft Graph CLI - can be consented with any Graph scope, including tenant-wide admin permissions.' }
        [pscustomobject]@{ AppId = 'de8bc8b5-d9f9-48b1-a8ad-b748da725064'; Name = 'Graph Explorer'; Reason = 'Browser-based, no install required - lowest-friction way to query Microsoft Graph with a signed-in user''s consented scopes.' }
        [pscustomobject]@{ AppId = '1b730954-1685-4b74-9bfd-dac224a7b894'; Name = 'Azure Active Directory PowerShell (legacy)'; Reason = 'Holds Directory.ReadWrite.All - full directory control via the deprecated AzureAD module.' }
        [pscustomobject]@{ AppId = '12128f48-ec9e-42f0-b203-ea49fb6af367'; Name = 'Microsoft Teams PowerShell Cmdlets'; Reason = 'Holds Group.ReadWrite.All and TeamSettings.ReadWrite.All - can modify any Team, channel, or Microsoft 365 group.' }
        [pscustomobject]@{ AppId = 'fb78d390-0c51-40cd-8e17-fdbfab77341b'; Name = 'Microsoft Exchange Online PowerShell'; Reason = 'Grants full Exchange Online admin impersonation - mailbox permissions, transport rules, connectors.' }
        [pscustomobject]@{ AppId = '9bc3ab49-b65d-410a-85ad-de819febfddc'; Name = 'Microsoft SharePoint Online Management Shell'; Reason = 'Grants full SharePoint Online tenant admin impersonation - site collections, sharing policy.' }
        [pscustomobject]@{ AppId = '9cee029c-6210-4654-90bb-17e6e9d36617'; Name = 'Power Platform CLI'; Reason = 'Holds Application.ReadWrite.All - can impersonate other app registrations to escalate privileges.' }
    )

    if ($MonitoredAppIds) {
        $highPrivilegeApps = @(foreach ($id in $MonitoredAppIds) {
                $known = $highPrivilegeApps | Where-Object { $_.AppId -eq $id } | Select-Object -First 1
                if ($known) { $known } else { [pscustomobject]@{ AppId = $id; Name = $id; Reason = 'Listed by the caller.' } }
            })
    }

    $appIdFilter = ($highPrivilegeApps.AppId | ForEach-Object { "appId eq '$_'" }) -join ' or '

    $params = @{
        'RelativeUri' = 'serviceprincipals'
        'Select'      = 'id,displayName,appId,appRoleAssignmentRequired,accountEnabled'
        'Filter'      = "($appIdFilter)"
    }

    $spns = Invoke-MtGraphRequest @params

    # Apps without a local service principal can still appear in sign-in logs. Creating the service principal
    # is required before user assignment can be enforced, so absence is a non-compliant state.
    $referenceLink = 'https://learn.microsoft.com/entra/identity-platform/howto-restrict-your-app-to-a-set-of-users'
    $entraPortalUrl = $__MtSession.AdminPortalUrl.Entra

    $appRows = foreach ($app in $highPrivilegeApps) {
        $spn = $spns | Where-Object { $_.appId -eq $app.AppId } | Select-Object -First 1

        if (-not $spn) {
            Write-Verbose "Test-MtHighPrivilegeServicePrincipalsForAllUsers: $($app.Name) ($($app.AppId)) is not provisioned in this tenant"
            [pscustomobject]@{
                Name           = $app.Name
                AppId          = $app.AppId
                Status         = 'Service principal missing (assignment not enforced)'
                NeedsAttention = $true
                SpnLink        = $referenceLink
                Reason         = $app.Reason
            }
        } else {
            # Evaluate appRoleAssignmentRequired on its own so a disabled service principal without assignment
            # configured is never reported as compliant - it would silently become open the moment it's re-enabled.
            $assignmentRequired = $spn.appRoleAssignmentRequired -eq $true
            $status = if ($assignmentRequired) {
                'Assignment required'
            } elseif ($spn.accountEnabled -eq $true) {
                'Open to all users'
            } else {
                'Disabled (assignment not required)'
            }
            Write-Verbose "Test-MtHighPrivilegeServicePrincipalsForAllUsers: $($spn.displayName) ($($spn.appId)) status: $status"
            [pscustomobject]@{
                Name           = $spn.displayName
                AppId          = $spn.appId
                Status         = $status
                NeedsAttention = -not $assignmentRequired -and -not ($AcceptDisabled -and $spn.accountEnabled -eq $false)
                SpnLink        = "$($entraPortalUrl)#view/Microsoft_AAD_IAM/ManagedAppMenuBlade/~/Properties/objectId/$($spn.id)/appId/$($spn.appId)"
                Reason         = $app.Reason
            }
        }
    }

    $buildAppTable = {
        param($Rows)
        $table = "| Application | Application Id | Status |`n"
        $table += "| --- | --- | --- |`n"
        foreach ($row in $Rows) {
            $nameCell = "[$(Get-MtSafeMarkdown $row.Name)]($($row.SpnLink) `"$($row.Reason)`")"
            $table += "| $nameCell | $($row.AppId) | $($row.Status) |`n"
        }
        return $table
    }

    $needsAttentionRows = $appRows | Where-Object { $_.NeedsAttention }
    $needsAttentionCount = ($needsAttentionRows | Measure-Object).Count
    $return = $needsAttentionCount -eq 0

    if ($return) {
        $testResultMarkdown = if ($AcceptDisabled) { "Well done. All monitored high-privilege first-party service principals present in this tenant require explicit user assignment or are disabled.`n`n" } else { "Well done. All monitored high-privilege first-party service principals present in this tenant require explicit user assignment.`n`n" }
        $testResultMarkdown += & $buildAppTable $appRows
    } else {
        $otherRows = $appRows | Where-Object { -not $_.NeedsAttention }
        $testResultMarkdown = "You have $needsAttentionCount high-privilege first-party applications that are not configured to require explicit user assignment.`n`n"
        $testResultMarkdown += "**Needs attention**`n`n"
        $testResultMarkdown += & $buildAppTable $needsAttentionRows
        $testResultMarkdown += "`n**Other monitored apps**`n`n"
        $testResultMarkdown += & $buildAppTable $otherRows
    }

    Add-MtTestResultDetail -Result $testResultMarkdown
    return $return
}
