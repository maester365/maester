function Test-MtSpExchangeAppAccessPolicy {
    <#
    .SYNOPSIS
    Check if service principals with Exchange permissions have application access policies configured.

    .DESCRIPTION
    Service principals with Exchange permissions can access all mailboxes by default. This test verifies that proper access policies are in place.

    .EXAMPLE
    Test-MtSpExchangeAppAccessPolicy

    Returns true if all service principals with Exchange permissions have access policies configured.
    Returns $null when the only finding is an app role assignment that it could not evaluate: the result is marked Investigate, and NUnit/JUnit exports ignore it instead of reporting a pass.

    .LINK
    https://maester.dev/docs/commands/Test-MtSpExchangeAppAccessPolicy
    #>
    [MaesterTest(
        Id = 'MT.1058',
        Title = 'Apps with tenant-wide mailbox permissions must be restricted.',
        Product = 'entra',
        RelatedProduct = 'exchange',
        Feature = 'app-consent',
        Area = 'applications',
        ResourceType = 'ServicePrincipal',
        Severity = 'Medium',
        UserImpact = 'Low',
        ImplementationCost = 'Medium',
        Mitre = 'T1114.002',
        Control = ('nist-800-53-r5:AC-6', 'nist-800-53-r5:AC-3'),
        Service = ('Graph', 'ExchangeOnline'),
        LongRunning,
        Author = 'l-gosling',
        Contributor = ('merill', 'SamErde', 'thomas-s-schmidt', 'julien-ly', 'FiraSenax')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    Write-Verbose 'Running Test-MtSpExchangeAppAccessPolicy'

    # Every app role assignment on Microsoft Graph and Office 365 Exchange Online, except the default access role, with
    # each role resolved on the API that defines it. Get-MtExoMailboxAppRoleAssignment lists the permissions an
    # application access policy restricts.
    $assignments = @(Get-MtExoMailboxAppRoleAssignment)
    $unresolvedAssignments = @($assignments | Where-Object { -not $_.Resolved })

    # Service principals with Exchange permissions, one record per app, in the order they were read.
    $permissionsByApp = [ordered]@{}
    foreach ($assignment in ($assignments | Where-Object { $_.PolicyRestrictable })) {
        $spId = [string]$assignment.ServicePrincipal.Id
        if (-not $permissionsByApp.Contains($spId)) {
            $permissionsByApp[$spId] = [PSCustomObject]@{
                ServicePrincipal = $assignment.ServicePrincipal
                Permissions      = [System.Collections.Generic.List[string]]::new()
            }
        }
        $permissionsByApp[$spId].Permissions.Add($assignment.Permission)
    }
    $principalsWithExchangePerms = foreach ($entry in $permissionsByApp.Values) {
        [PSCustomObject]@{
            Id          = $entry.ServicePrincipal.Id
            DisplayName = $entry.ServicePrincipal.DisplayName
            AppId       = $entry.ServicePrincipal.AppId
            Permissions = $entry.Permissions -join ', '
        }
    }

    # App IDs named by RestrictAccess application access policies.
    $restrictedAppIds = @(Get-MtExoRestrictAccessPolicyAppId)

    $missingPolicies = @()
    $appsWithPolicies = @()
    # A RestrictAccess policy created with -AppId * applies to every application.
    $restrictsAllApps = '*' -in $restrictedAppIds
    foreach ($sp in $principalsWithExchangePerms) {
        $hasPolicy = $restrictsAllApps -or [string]$sp.AppId -in $restrictedAppIds
        if (-not $hasPolicy) {
            $missingPolicies += $sp
        } else {
            $appsWithPolicies += $sp
        }
    }

    $appsWithExchangePermissionsCount = ($principalsWithExchangePerms | Measure-Object).Count
    $invalidCount = ($missingPolicies | Measure-Object).Count
    $result = $invalidCount -eq 0
    # An assignment that could not be resolved is not evidence of compliance: no failure, but not a pass either.
    $needsReview = $result -and $unresolvedAssignments.Count -gt 0
    $praise = if ($needsReview) { '' } else { 'Well done. ' }

    if ($appsWithExchangePermissionsCount -eq 0) {
        $testResultMarkdown = "${praise}No applications with Exchange permissions were found."
    } elseif ($result) {
        $testResultMarkdown = "${praise}All **$appsWithExchangePermissionsCount** applications with Exchange permissions have matching RestrictAccess policies configured."
    } else {
        $testResultMarkdown = "Found **$appsWithExchangePermissionsCount** applications with Exchange permissions. **$invalidCount** application(s) do not have a matching RestrictAccess policy configured."

        $missingPoliciesMarkdown = "`n`n### Applications Missing Matching RestrictAccess Policies`n`n"
        $missingPoliciesMarkdown += "| Application | Application ID | Exchange Permissions |`n"
        $missingPoliciesMarkdown += "| --- | --- | --- |`n"

        foreach ($app in ($missingPolicies | Sort-Object -Property DisplayName)) {
            $portalLink = Get-MtLinkServicePrincipal -ServicePrincipal $app -Blade Permissions
            $missingPoliciesMarkdown += "| $portalLink | $($app.AppId) | $($app.Permissions) |`n"
        }

        $testResultMarkdown += $missingPoliciesMarkdown
    }

    if ($appsWithPolicies.Count -gt 0 -and $invalidCount -gt 0) {
        $testResultMarkdown += "`n`n**Applications with matching RestrictAccess policies configured:** $($appsWithPolicies.Count)"
    }

    if ($unresolvedAssignments.Count -gt 0) {
        $testResultMarkdown += "`n`n### App Role Assignments Not Evaluated`n`n"
        $testResultMarkdown += "These assignments name an app role that the API does not define, so this check cannot tell what they grant. Review them before reading this result as a pass.`n`n"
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
    return $result
}
