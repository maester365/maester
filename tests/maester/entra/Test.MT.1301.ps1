function Test-MtExoAppRbacCandidate {
    <#
    .SYNOPSIS
    Checks for apps whose mailbox permissions are limited only by an Exchange Online application access policy.

    .DESCRIPTION
    An app granted a mailbox permission in Microsoft Entra ID, such as Mail.Read in Microsoft Graph or
    full_access_as_app in Office 365 Exchange Online, can use it on every mailbox. An application access policy with
    RestrictAccess limits that grant to a set of mailboxes. Microsoft has replaced application access policies with
    RBAC for Applications, which grants the permission in Exchange Online with a resource scope.

    The check fails when an app holds a permission that a RestrictAccess policy limits, so the app should move to
    RBAC for Applications. Apps that no policy limits are reported by MT.1058. A Microsoft Graph grant that MT.1252
    reports, because the app also holds that permission or a narrower one it includes through a scoped RBAC for
    Applications assignment, is left out. App role assignments on apps a policy limits, whose role the API does not
    define, are listed for review: when they are the only finding, the result is marked for investigation and the
    function returns $null.

    .EXAMPLE
    Test-MtExoAppRbacCandidate

    Returns false and lists each app whose mailbox permissions are limited only by an application access policy.

    .LINK
    https://maester.dev/docs/tests/MT.1301
    #>
    [MaesterTest(
        Id = 'MT.1301',
        Title = 'Apps whose mailbox permissions are limited only by an application access policy should move to RBAC for Applications.',
        Product = 'entra',
        RelatedProduct = 'exchange',
        Feature = 'app-consent',
        Area = 'applications',
        ResourceType = 'ServicePrincipal',
        Severity = 'Low',
        UserImpact = 'Low',
        ImplementationCost = 'Medium',
        Mitre = 'T1114.002',
        Control = ('nist-800-53-r5:AC-6', 'nist-800-53-r5:AC-3'),
        Service = ('Graph', 'ExchangeOnline'),
        LongRunning,
        Author = 'Dfrank77'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    # App IDs named by RestrictAccess application access policies. A policy created with -AppId * returns '*'.
    $restrictedAppIds = @(Get-MtExoRestrictAccessPolicyAppId)
    if ($restrictedAppIds.Count -eq 0) {
        Add-MtTestResultDetail -Result 'Well done. No application access policy with RestrictAccess exists, so no app relies on one.'
        return $true
    }
    $restrictsAllApps = '*' -in $restrictedAppIds

    # Every app role assignment on Microsoft Graph and Office 365 Exchange Online, kept to the apps a policy limits.
    $assignments = @(Get-MtExoMailboxAppRoleAssignment | Where-Object {
            $restrictsAllApps -or [string]$_.ServicePrincipal.AppId -in $restrictedAppIds
        })
    $unresolvedAssignments = @($assignments | Where-Object { -not $_.Resolved })

    # The permissions in scoped RBAC for Applications assignments, by the app's service principal object ID.
    $scopedRbacPermissions = @{}
    foreach ($rbacAssignment in @(Get-MtExoAppRbacAssignment | Where-Object { $_.Scope })) {
        if (-not $scopedRbacPermissions.ContainsKey($rbacAssignment.App)) {
            $scopedRbacPermissions[$rbacAssignment.App] = [System.Collections.Generic.List[string]]::new()
        }
        $scopedRbacPermissions[$rbacAssignment.App].AddRange([string[]]@($rbacAssignment.Permissions))
    }

    # Grants a policy limits. A Microsoft Graph grant that is the same as or broader than a permission the app holds
    # through a scoped RBAC for Applications assignment is reported by MT.1252, so it is left out here.
    $grants = @($assignments | Where-Object { $_.PolicyRestrictable } | Where-Object {
            $grant = $_
            $spId = [string]$grant.ServicePrincipal.Id
            $reportedByMT1252 = $grant.ApiAppId -eq '00000003-0000-0000-c000-000000000000' -and
                $scopedRbacPermissions.ContainsKey($spId) -and
                @($scopedRbacPermissions[$spId] |
                    Where-Object { $_ -and (Test-MtExoPermissionCoverage -Grant $grant.Permission -Permission $_) }).Count -gt 0
            -not $reportedByMT1252
        })

    # One record per app, in the order the apps were read.
    $permissionsByApp = [ordered]@{}
    foreach ($grant in $grants) {
        $spId = [string]$grant.ServicePrincipal.Id
        if (-not $permissionsByApp.Contains($spId)) {
            $permissionsByApp[$spId] = [PSCustomObject]@{
                ServicePrincipal = $grant.ServicePrincipal
                Permissions      = [System.Collections.Generic.List[string]]::new()
            }
        }
        $permissionsByApp[$spId].Permissions.Add($grant.Permission)
    }
    $findings = @(foreach ($entry in $permissionsByApp.Values) {
            [PSCustomObject]@{
                Id          = $entry.ServicePrincipal.Id
                DisplayName = $entry.ServicePrincipal.DisplayName
                AppId       = $entry.ServicePrincipal.AppId
                Permissions = $entry.Permissions -join ', '
            }
        })

    # An assignment that could not be resolved is not evidence of compliance: no failure, but not a pass either.
    $needsReview = $findings.Count -eq 0 -and $unresolvedAssignments.Count -gt 0

    if ($findings.Count -gt 0) {
        $testResultMarkdown = "These **$($findings.Count)** app(s) should move to RBAC for Applications. Their mailbox permissions from Microsoft Entra ID are limited to a set of mailboxes only by an application access policy, which Microsoft has replaced with RBAC for Applications.`n`n"
        $testResultMarkdown += "| Application | Application ID | Permissions limited only by a policy |`n"
        $testResultMarkdown += "| --- | --- | --- |`n"
        foreach ($finding in ($findings | Sort-Object -Property DisplayName)) {
            $portalLink = Get-MtLinkServicePrincipal -ServicePrincipal $finding -Blade Permissions
            $testResultMarkdown += "| $portalLink | $($finding.AppId) | $($finding.Permissions) |`n"
        }
    } elseif ($needsReview) {
        $testResultMarkdown = 'No app was found whose mailbox permissions are limited only by an application access policy, but some app role assignments could not be evaluated.'
    } else {
        $testResultMarkdown = 'Well done. No app relies only on an application access policy to limit its mailbox permissions.'
    }

    if ($unresolvedAssignments.Count -gt 0) {
        $testResultMarkdown += "`n`n### App Role Assignments Not Evaluated`n`n"
        $testResultMarkdown += "These assignments, on apps an application access policy limits, name an app role that the API does not define, so this check cannot tell what they grant. Review them before reading this result as a pass.`n`n"
        $testResultMarkdown += "| Application | API | App Role ID |`n"
        $testResultMarkdown += "| --- | --- | --- |`n"
        foreach ($unresolved in $unresolvedAssignments) {
            $portalLink = Get-MtLinkServicePrincipal -ServicePrincipal $unresolved.ServicePrincipal -Blade Permissions
            $testResultMarkdown += "| $portalLink | $(Get-MtSafeMarkdown $unresolved.Api) | $(Get-MtSafeMarkdown $unresolved.AppRoleId) |`n"
        }
    }

    if ($needsReview) {
        Add-MtTestResultDetail -Result $testResultMarkdown -Investigate
        # NUnit/JUnit exports an Investigate result from the return value: $true would be exported as a pass.
        return $null
    }
    Add-MtTestResultDetail -Result $testResultMarkdown
    return $findings.Count -eq 0
}
