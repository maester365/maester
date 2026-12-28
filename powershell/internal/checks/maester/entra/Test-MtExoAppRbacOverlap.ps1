function Test-MtExoAppRbacOverlap {
    <#
    .SYNOPSIS
    Checks that apps scoped with Exchange RBAC for Applications don't also hold the same or a broader permission tenant-wide in Microsoft Entra ID.

    .DESCRIPTION
    RBAC for Applications in Exchange Online grants an app a permission, such as Mail.Read, scoped to a set of mailboxes.
    Permissions granted in Exchange and in Microsoft Entra ID add together. If the app also holds the same Microsoft Graph
    application permission in Entra ID, or a broader one that includes it such as Mail.ReadWrite, that grant covers every
    mailbox, so the Exchange scope has no effect.

    Returns $null when nothing else fails and a Microsoft Graph app role assignment could not be evaluated: the result
    is marked Investigate, and NUnit/JUnit exports ignore it instead of reporting a pass.

    .EXAMPLE
    Test-MtExoAppRbacOverlap

    Returns true if no app holds the same or a broader permission through both an Exchange RBAC assignment and a tenant-wide Microsoft Graph grant.

    .LINK
    https://maester.dev/docs/commands/Test-MtExoAppRbacOverlap
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    # Exchange RBAC for Applications assignments made to apps, with the permissions each role grants and the
    # resource scope it is limited to.
    $assignments = @(Get-MtExoAppRbacAssignment)

    if ($assignments.Count -eq 0) {
        Add-MtTestResultDetail -Result 'Well done. No apps have Exchange RBAC for Applications assignments, so there is no overlap with Microsoft Entra ID grants.'
        return $true
    }

    # An Application Access Policy with RestrictAccess limits an app's Entra grant to a set of mailboxes,
    # so for those apps a policy-supported Entra grant does not cover every mailbox. They are listed for review, not failed.
    # A policy created with -AppId '*' applies to all applications.
    $restrictedAppIds = @(Get-MtExoRestrictAccessPolicyAppId)

    $findings = @()
    $restrictedFindings = @()
    $unresolvedAssignments = @()
    foreach ($appGroup in ($assignments | Group-Object -Property App)) {
        $servicePrincipalId = $appGroup.Name

        # The App value on an Exchange assignment is the service principal's object ID in Microsoft Entra ID.
        $servicePrincipal = Invoke-MtGraphRequest -RelativeUri "servicePrincipals/$servicePrincipalId"
        # The app's Microsoft Graph application permissions, which apply tenant-wide.
        $graphAssignments = @(Get-MtExoMailboxAppRoleAssignment -ServicePrincipal $servicePrincipal -ApiAppId '00000003-0000-0000-c000-000000000000')
        $graphGrants = @($graphAssignments | Where-Object { $_.Resolved -and $_.Permission })
        # A role Microsoft Graph does not define can't be compared with the Exchange permission, so it is reported
        # instead of being read as no overlap. Only an app with a scoped assignment has a scope it could undo.
        if (@($appGroup.Group | Where-Object { $_.Scope }).Count -gt 0) {
            $unresolvedAssignments += @($graphAssignments | Where-Object { -not $_.Resolved })
        }

        foreach ($assignment in $appGroup.Group) {
            # An assignment with no resource scope already covers every mailbox in Exchange, so there is no scope to undo.
            if (-not $assignment.Scope) { continue }

            foreach ($permission in $assignment.Permissions) {
                # Tenant-wide grants that give at least this access: the same permission, or a broader one that includes it.
                # Roles with no Graph twin, such as 'Application EWS.AccessAsApp', never match and are skipped.
                $coveringGrants = @($graphGrants | Where-Object { Test-MtExoPermissionCoverage -Grant $_.Permission -Permission $permission })

                foreach ($grant in $coveringGrants) {
                    $finding = [PSCustomObject]@{
                        Id          = $servicePrincipal.id
                        DisplayName = $servicePrincipal.displayName
                        AppId       = $servicePrincipal.appId
                        Permission  = $permission
                        GraphGrant  = $grant.Permission
                        Scope       = $assignment.Scope
                    }
                    # A policy only limits the Entra grant if it supports that permission.
                    $isRestricted = '*' -in $restrictedAppIds -or [string]$servicePrincipal.appId -in $restrictedAppIds
                    if ($isRestricted -and $grant.PolicyRestrictable) {
                        $restrictedFindings += $finding
                    } else {
                        $findings += $finding
                    }
                }
            }
        }
    }

    # Apps whose Entra grant is limited by an Application Access Policy, listed for review.
    $restrictedResult = ''
    if ($restrictedFindings.Count -gt 0) {
        $restrictedResult = "`n`nThese apps also hold the permission in Microsoft Entra ID, but an Application Access Policy limits that grant to a set of mailboxes, so they are not counted as failures. Review that the policy scope is no broader than the Exchange scope, and plan to move to RBAC for Applications, which replaces Application Access Policies.`n`n"
        $restrictedResult += "| Application | Application ID | Exchange permission | Entra grant | Exchange scope |`n"
        $restrictedResult += "| --- | --- | --- | --- | --- |`n"
        foreach ($finding in ($restrictedFindings | Sort-Object -Property DisplayName, Permission, GraphGrant)) {
            $portalLink = Get-MtLinkServicePrincipal -ServicePrincipal $finding -Blade Permissions
            $restrictedResult += "| $portalLink | $($finding.AppId) | $($finding.Permission) | $($finding.GraphGrant) | $($finding.Scope) |`n"
        }
    }

    # Microsoft Graph assignments whose role Microsoft Graph does not define, on apps with a scoped Exchange assignment.
    $unresolvedResult = ''
    if ($unresolvedAssignments.Count -gt 0) {
        $unresolvedResult = "`n`n### App Role Assignments Not Evaluated`n`n"
        $unresolvedResult += "These Microsoft Graph assignments, on apps with a scoped Exchange RBAC for Applications assignment, name an app role that Microsoft Graph does not define, so this check cannot tell whether they include the scoped permission. Review them before reading this result as a pass.`n`n"
        $unresolvedResult += "| Application | API | App Role ID |`n"
        $unresolvedResult += "| --- | --- | --- |`n"
        foreach ($unresolved in $unresolvedAssignments) {
            $portalLink = Get-MtLinkServicePrincipal -ServicePrincipal $unresolved.ServicePrincipal -Blade Permissions
            $unresolvedResult += "| $portalLink | $(Get-MtSafeMarkdown $unresolved.Api) | $(Get-MtSafeMarkdown $unresolved.AppRoleId) |`n"
        }
    }

    if ($findings.Count -eq 0) {
        $appCount = @($assignments.App | Select-Object -Unique).Count
        if ($unresolvedAssignments.Count -gt 0) {
            # An assignment that could not be resolved is not evidence of compliance: no failure, but not a pass either.
            Add-MtTestResultDetail -Result ("None of the **$appCount** apps with Exchange RBAC for Applications assignments were found to hold an unrestricted tenant-wide grant that undoes the Exchange scope, but some app role assignments could not be evaluated." + $restrictedResult + $unresolvedResult) -Investigate
            # NUnit/JUnit exports an Investigate result from the return value: $true would be exported as a pass.
            return $null
        }
        if ($restrictedFindings.Count -gt 0) {
            # Overlaps exist, but every one is limited by an Application Access Policy, so say so instead of reporting no overlap.
            Add-MtTestResultDetail -Result ("None of the **$appCount** apps with Exchange RBAC for Applications assignments hold an unrestricted tenant-wide grant that undoes the Exchange scope. Some overlaps are limited by an Application Access Policy and need review." + $restrictedResult)
        } else {
            Add-MtTestResultDetail -Result "Well done. None of the **$appCount** apps with Exchange RBAC for Applications assignments also hold the same or a broader permission tenant-wide in Microsoft Entra ID."
        }
        return $true
    }

    $result = "These apps hold a permission through a scoped Exchange RBAC assignment and the same or a broader permission through a tenant-wide Microsoft Graph grant in Microsoft Entra ID. The Entra grant covers every mailbox, so the Exchange scope has no effect.`n`n"
    $result += "| Application | Application ID | Exchange permission | Entra grant | Exchange scope with no effect |`n"
    $result += "| --- | --- | --- | --- | --- |`n"
    foreach ($finding in ($findings | Sort-Object -Property DisplayName, Permission, GraphGrant)) {
        $portalLink = Get-MtLinkServicePrincipal -ServicePrincipal $finding -Blade Permissions
        $result += "| $portalLink | $($finding.AppId) | $($finding.Permission) | $($finding.GraphGrant) | $($finding.Scope) |`n"
    }

    Add-MtTestResultDetail -Result ($result + $restrictedResult + $unresolvedResult)
    return $false
}
