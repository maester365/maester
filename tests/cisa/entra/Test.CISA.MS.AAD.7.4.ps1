function Test-MtCisaPermanentRoleAssignment {
    <#
    .SYNOPSIS
    Checks for permanent active role assignments

    .DESCRIPTION
    Permanent active role assignments SHALL NOT be allowed for highly privileged roles.

    .EXAMPLE
    Test-MtCisaPermanentRoleAssignment

    Returns true if no roles have permanent active assignments

    .LINK
    https://maester.dev/docs/commands/Test-MtCisaPermanentRoleAssignment
    #>
    [MaesterTest(
        Id = 'CISA.MS.AAD.7.4',
        Title = 'Permanent active role assignments SHALL NOT be allowed for highly privileged roles.',
        Product = 'entra',
        Feature = 'privileged-identity-management',
        Area = 'privileged-access',
        ResourceType = 'DirectoryRole',
        Severity = 'High',
        UserImpact = 'Low',
        ImplementationCost = 'Medium',
        Mitre = 'T1098.003',
        Control = 'cisa-scuba:MS.AAD.7.4',
        Service = 'Graph',
        License = ('AAD_PREMIUM_P2', 'Entra_Identity_Governance'),
        Author = 'soulemike',
        Contributor = ('michaelmsonne', 'JeanPhilippeGeorge', 'JeremyFinney-lgtm', 'raidoo9')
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
                $assignments = @(Invoke-MtGraphRequest @assignmentsSplat -ErrorAction Stop)
            }
            catch {
                if ($_.ErrorDetails.Message -match '"code"\s*:\s*"AadPremiumLicenseRequired"') {
                    Add-MtTestResultDetail -SkippedBecause NotLicensedEntraIDP2OrGovernance
                    return $null
                }
                throw
            }

            foreach ($assignment in $assignments) {
                $expirationType = [string]$assignment.scheduleInfo.expiration.type
                if ([string]::IsNullOrWhiteSpace($expirationType)) {
                    throw "Assignment '$($assignment.id)' for role '$($role.displayName)' did not return an expiration type."
                }
                if ($expirationType -ne 'noExpiration') {
                    continue
                }

                $principalId = [string]$assignment.principalId
                if ([string]::IsNullOrWhiteSpace($principalId)) {
                    throw "Permanent assignment '$($assignment.id)' for role '$($role.displayName)' did not return a principal ID."
                }

                $principalType = ([string]$assignment.principal.'@odata.type') -replace '^#microsoft\.graph\.', ''
                if (-not $principalType) {
                    $principalType = 'Unknown'
                }

                $principalName = if ($assignment.principal.displayName) {
                    [string]$assignment.principal.displayName
                }
                elseif ($assignment.principal.userPrincipalName) {
                    [string]$assignment.principal.userPrincipalName
                }
                else {
                    $principalId
                }

                [pscustomobject]@{
                    Role          = [string]$role.displayName
                    PrincipalId   = $principalId
                    PrincipalType = $principalType
                    PrincipalName = $principalName
                    Excluded      = $principalId -in $emergencyIds
                }
            }
        }
    )
    $failedAssignments = @($roleAssignments | Where-Object { -not $_.Excluded })
    $testResult = $failedAssignments.Count -eq 0

    if ($testResult) {
        $testResultMarkdown = "Well done. Your tenant has no non-excluded active assignments without expiration to highly privileged roles.`n`n**Data source:** Microsoft Graph PIM role-management data."
    }
    else {
        $testResultMarkdown = "Your tenant has active assignments without expiration to highly privileged roles that are not listed in EmergencyAccessAccounts.`n`n**Data source:** Microsoft Graph PIM role-management data."
    }

    if ($roleAssignments.Count -gt 0) {
        $result = "| Role | Principal Type | Display Name | Status |`n"
        $result += "| --- | --- | --- | --- |`n"
        foreach ($roleAssignment in ($roleAssignments | Sort-Object Role, PrincipalName)) {
            $status = if ($roleAssignment.Excluded) {
                '✅ Excluded'
            }
            else {
                '❌ No Expiration'
            }
            $result += "| $(Get-MtSafeMarkdown $roleAssignment.Role) | $(Get-MtSafeMarkdown $roleAssignment.PrincipalType) | $(Get-MtSafeMarkdown $roleAssignment.PrincipalName) | $status |`n"
        }

        $testResultMarkdown += "`n`n$result"
    }

    Add-MtTestResultDetail -Result $testResultMarkdown
    return $testResult
}
