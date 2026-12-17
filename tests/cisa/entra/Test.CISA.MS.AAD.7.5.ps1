function Test-MtCisaUnmanagedRoleAssignment {
    <#
    .SYNOPSIS
    Checks for active role assignments with no start time

    .DESCRIPTION
    Provisioning users to highly privileged roles SHALL NOT occur outside of a PAM system.

    .EXAMPLE
    Test-MtCisaUnmanagedRoleAssignment

    Returns true if all role assignments to highly privileged roles have a start time, apart from those of the accounts
    and groups listed in the EmergencyAccessAccounts setting.

    .LINK
    https://maester.dev/docs/commands/Test-MtCisaUnmanagedRoleAssignment
    #>
    [MaesterTest(
        Id = 'CISA.MS.AAD.7.5',
        Title = 'Provisioning users to highly privileged roles SHALL NOT occur outside of a PAM system.',
        Product = 'entra',
        Feature = 'privileged-identity-management',
        Area = 'privileged-access',
        ResourceType = 'DirectoryRole',
        Severity = 'High',
        UserImpact = 'Low',
        ImplementationCost = 'Medium',
        Mitre = 'T1098.003',
        Control = 'cisa-scuba:MS.AAD.7.5',
        Service = 'Graph',
        License = ('AAD_PREMIUM_P2', 'Entra_Identity_Governance'),
        Author = 'soulemike',
        Contributor = ('michaelmsonne', 'JeremyFinney-lgtm', 'merill')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Emergency access (break glass) accounts and groups, from the EmergencyAccessAccounts setting.
        [MaesterParameter(Setting = 'EmergencyAccessAccounts')]
        [object[]] $EmergencyAccessAccounts = @()
    )

    $roles = @(Get-MtRole -CisaHighlyPrivilegedRoles)
    $emergencyIds = @(Get-MtEmergencyAccessAccount -Account $EmergencyAccessAccounts | ForEach-Object { $_.ObjectId })

    $roleAssignments = @(
        foreach ($role in $roles) {
            $assignmentsSplat = @{
                ApiVersion      = "v1.0"
                RelativeUri     = "roleManagement/directory/roleAssignmentSchedules"
                Filter          = "roleDefinitionId eq '$($role.id)' and assignmentType eq 'Assigned'"
                QueryParameters = @{
                    expand = "principal"
                }
            }
            try {
                $assignments = @(Invoke-MtGraphRequest @assignmentsSplat -ErrorAction Stop | Where-Object {
                        $null -eq $_.createdUsing -or
                        $null -eq $_.scheduleInfo.startDateTime })
            } catch {
                if ($_.ErrorDetails.Message -match '"code"\s*:\s*"AadPremiumLicenseRequired"') {
                    Add-MtTestResultDetail -SkippedBecause NotLicensedEntraIDP2OrGovernance
                    return $null
                }
                throw
            }

            foreach ($assignment in $assignments) {
                $principalId = if ($assignment.principalId) { [string]$assignment.principalId } else { [string]$assignment.principal.id }
                [pscustomobject]@{
                    Role      = [string]$role.displayName
                    Principal = $assignment.principal
                    Excluded  = (-not [string]::IsNullOrWhiteSpace($principalId)) -and ($principalId -in $emergencyIds)
                }
            }
        }
    )

    $failedAssignments = @($roleAssignments | Where-Object { -not $_.Excluded })
    $testResult = $failedAssignments.Count -eq 0

    if ($testResult) {
        $testResultMarkdown = "Well done. Your tenant has no unmanaged active role assignments, apart from the accounts listed in EmergencyAccessAccounts.`n`n**Data source:** Microsoft Graph PIM role-management data."
    } else {
        $testResultMarkdown = "Your tenant has active assignments without a start date that are not listed in EmergencyAccessAccounts.`n`n**Data source:** Microsoft Graph PIM role-management data."
    }

    if ($roleAssignments.Count -gt 0) {
        $entraPortalUrl = $__MtSession.AdminPortalUrl.Entra
        $result = "| Role | Principal Type | Display Name | Status |`n"
        $result += "| --- | --- | --- | --- |`n"
        foreach ($roleAssignment in ($roleAssignments | Sort-Object Role, { $_.Principal.displayName })) {
            $principal = $roleAssignment.Principal
            $principalType = ([string]$principal.'@odata.type').Split('.')[-1]
            $portalDeepLink = switch ($principal.'@odata.type') {
                '#microsoft.graph.user' { "$($entraPortalUrl)#view/Microsoft_AAD_UsersAndTenants/UserProfileMenuBlade/~/overview/userId/$($principal.id)" }
                '#microsoft.graph.servicePrincipal' { "$($entraPortalUrl)#view/Microsoft_AAD_IAM/ManagedAppMenuBlade/~/Overview/objectId/$($principal.id)" }
                '#microsoft.graph.group' { "$($entraPortalUrl)#view/Microsoft_AAD_IAM/GroupDetailsMenuBlade/~/Overview/groupId/$($principal.id)" }
                default { $null }
            }
            $displayName = if ($portalDeepLink) {
                "[$(Get-MtSafeMarkdown $principal.displayName)]($portalDeepLink)"
            } else {
                Get-MtSafeMarkdown $principal.displayName
            }
            $status = if ($roleAssignment.Excluded) { '✅ Excluded' } else { '❌ No Start Date' }
            $result += "| $(Get-MtSafeMarkdown $roleAssignment.Role) | $(Get-MtSafeMarkdown $principalType) | $displayName | $status |`n"
        }

        $testResultMarkdown += "`n`n$result"
    }

    Add-MtTestResultDetail -Result $testResultMarkdown

    return $testResult
}
