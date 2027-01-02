function Test-MtHighRiskAppPermissions {
    <#
    .SYNOPSIS
    Check if any applications or service principals have high risk Graph permissions that can lead to direct or indirect paths
    to Global Administrator and full tenant takeover. The permissions are based on the research published at https://github.com/emiliensocchi/azure-tiering/tree/main.

    .DESCRIPTION
    Applications that use Graph API permissions with a risk of having a direct or indirect path to Global Administrator and full tenant takeover.

    .EXAMPLE
    Test-MtHighRiskAppPermissions

    Returns true if no application has Tier-0 graph permissions

    .LINK
    https://maester.dev/docs/commands/Test-MtHighRiskAppPermissions
    #>
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'This test checks multiple permissions.')]
    [OutputType([bool])]
    param(
        # Check for direct path to Global Administrator or indirect path through a combination of permissions. Default is "All".
        [ValidateSet('All', 'Direct', 'Indirect')]
        [String] $AttackPath = 'All'
    )

    $allCriticalGraphPermissions = @(Get-MtHighRiskGraphPermission)

    $return = $true

    Write-Verbose 'Test-MtHighRiskAppPermissions: Checking applications for high-risk permissions'
    $allApiAssignments = [System.Collections.Generic.List[PSCustomObject]]::new()

    $allServicePrincipals = @(Invoke-MtGraphRequest -RelativeUri 'servicePrincipals' | Where-Object { -not [string]::IsNullOrEmpty($_.Id) })

    # Two requests for each service principal. Invoke-MtGraphRequest sends them to Microsoft Graph twenty to a batch,
    # so a tenant with 1,000 service principals costs 100 round trips, not 2,000. The responses come back as one
    # list, so each is matched to its service principal by the id it carries: principalId on an app role assignment,
    # clientId on a delegated permission grant.
    $appRoleAssignmentsByPrincipal = @{}
    $permissionGrantsByClient = @{}
    if ($allServicePrincipals.Count -gt 0) {
        $appRoleAssignmentUris = @($allServicePrincipals | ForEach-Object { "servicePrincipals/$($_.Id)/appRoleAssignments" })
        foreach ($appRoleAssignment in (Invoke-MtGraphRequest -RelativeUri $appRoleAssignmentUris)) {
            $principalId = [string]$appRoleAssignment.principalId
            if (-not $appRoleAssignmentsByPrincipal.ContainsKey($principalId)) {
                $appRoleAssignmentsByPrincipal[$principalId] = [System.Collections.Generic.List[object]]::new()
            }
            $appRoleAssignmentsByPrincipal[$principalId].Add($appRoleAssignment)
        }

        $permissionGrantUris = @($allServicePrincipals | ForEach-Object { "servicePrincipals/$($_.Id)/oauth2PermissionGrants" })
        foreach ($permissionGrant in (Invoke-MtGraphRequest -RelativeUri $permissionGrantUris)) {
            $clientId = [string]$permissionGrant.clientId
            if (-not $permissionGrantsByClient.ContainsKey($clientId)) {
                $permissionGrantsByClient[$clientId] = [System.Collections.Generic.List[object]]::new()
            }
            $permissionGrantsByClient[$clientId].Add($permissionGrant)
        }
    }

    foreach ($sp in $allServicePrincipals) {
        $spId = [string]$sp.Id
        $spUrl = "https://entra.microsoft.com/#view/Microsoft_AAD_IAM/ManagedAppMenuBlade/~/Overview/objectId/$($sp.id)/appId/$($sp.appId)"

        foreach ($appRoleAssignment in @($appRoleAssignmentsByPrincipal[$spId])) {
            if ($null -eq $appRoleAssignment) { continue }
            $allApiAssignments.Add([PSCustomObject]@{
                    appDisplayName = $sp.appDisplayName
                    objectId       = $sp.Id
                    appId          = $sp.appId
                    appUrl         = $spUrl
                    permissionId   = $appRoleAssignment.appRoleId
                    permissionName = $null
                    type           = 'Application'
                })
        }

        foreach ($permissionGrant in @($permissionGrantsByClient[$spId])) {
            if ($null -eq $permissionGrant -or [string]::IsNullOrWhiteSpace($permissionGrant.scope)) { continue }
            foreach ($scope in $permissionGrant.scope.Split(' ')) {
                $allApiAssignments.Add([PSCustomObject]@{
                        appDisplayName = $sp.appDisplayName
                        objectId       = $sp.Id
                        appId          = $sp.appId
                        appUrl         = $spUrl
                        permissionId   = $null
                        permissionName = $scope.Trim()
                        type           = 'Delegated'
                    })
            }
        }
    }

    if ($attackPath -ne 'All') {
        $allCriticalGraphPermissionsToCheck = $allCriticalGraphPermissions | Where-Object { $_.Path -eq $attackPath }
        $attackPathStr = $attackPath.ToLower()
    } else {
        $attackPathStr = 'direct or indirect'
        $allCriticalGraphPermissionsToCheck = $allCriticalGraphPermissions
    }

    $allAssignedCriticalPermissions = [System.Collections.Generic.List[PSCustomObject]]::new()
    foreach ($apiAssignment in $allApiAssignments) {
        foreach ($criticalGraphPermission in $allCriticalGraphPermissionsToCheck) {
            $compareAssignment = if ($apiAssignment.type -eq 'Application') { $apiAssignment.permissionId } else { $apiAssignment.permissionName }
            $compareGraphPermission = if ($apiAssignment.type -eq 'Application') { $criticalGraphPermission.Id } else { $criticalGraphPermission.Name }

            if (($compareAssignment -eq $compareGraphPermission) -and ($apiAssignment.type -eq $criticalGraphPermission.Type)) {
                $allAssignedCriticalPermissions.Add([PSCustomObject]@{
                        ApplicationName = $apiAssignment.appDisplayName
                        ApplicationId   = $apiAssignment.appId
                        ApplicationUrl  = $apiAssignment.appUrl
                        PermissionName  = $criticalGraphPermission.Name
                        PermissionType  = $criticalGraphPermission.Type
                        AttackPath      = $criticalGraphPermission.Path
                    })
            }
        }
    }
    $return = if (($allAssignedCriticalPermissions | Measure-Object).Count -eq 0) { $true } else { $false }

    if ($return) {
        $testResultMarkdown = "Well done. No application has graph permissions with a risk of having a $($attackPathStr) path to Global Administrator and full tenant takeover."
    } else {
        $testResultMarkdown = "At least one application has graph permissions with a risk of having a $($attackPathStr) path to Global Administrator and full tenant takeover.`n`n%TestResult%"

        $result = "| ApplicationName | ApplicationId | PermissionName | PermissionType | AttackPath |`n"
        $result += "| --- | --- | --- | --- | --- |`n"
        foreach ($assignedCriticalPermission in $allAssignedCriticalPermissions) {
            $appMdLink = "[$(Get-MtSafeMarkdown $assignedCriticalPermission.ApplicationName)]($($assignedCriticalPermission.ApplicationUrl))"
            $result += "| $($appMdLink) | $($assignedCriticalPermission.ApplicationId) | $($assignedCriticalPermission.PermissionName) | $($assignedCriticalPermission.PermissionType) | $($assignedCriticalPermission.AttackPath) |`n"
        }
        $testResultMarkdown = $testResultMarkdown -replace '%TestResult%', $result
    }

    Add-MtTestResultDetail -Result $testResultMarkdown
    return $return
}
