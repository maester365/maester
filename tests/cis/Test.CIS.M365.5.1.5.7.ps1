function Test-MtCisWorkloadIdentityPrivilegedRole {
    <#
    .SYNOPSIS
        Checks that workload identities do not hold privileged roles permanently.

    .DESCRIPTION
        Reads the privileged directory roles (custom and built-in, isPrivileged) and their active assignments. Each
        assignment to a service principal or agent identity must have an end time; without Microsoft Entra ID P2 or
        Governance no time-bound assignment exists, so every such assignment fails. A group that holds a privileged
        role must not have a service principal or agent identity as a member. When the members of such a group cannot
        be read, the result asks for investigation.
        CIS Microsoft 365 Foundations Benchmark v8.0.0 (5.1.5.7, L2)

    .EXAMPLE
        Test-MtCisWorkloadIdentityPrivilegedRole

        Returns true if no workload identity holds a privileged role without an end time.

    .LINK
        https://maester.dev/docs/tests/CIS.M365.5.1.5.7
    #>
    [MaesterTest(
        Id = 'CIS.M365.5.1.5.7',
        Title = 'Ensure workload identities are not permanently assigned privileged roles',
        Product = 'entra',
        Feature = 'roles',
        Area = 'privileged-access',
        ResourceType = 'ServicePrincipal',
        Severity = 'High',
        UserImpact = 'Low',
        ImplementationCost = 'Medium',
        Mitre = ('T1078.004', 'T1098.003'),
        Control = ('cis-m365:5.1.5.7', 'nist-800-53-r5:AC-6'),
        Service = 'Graph',
        Author = 'royklo'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $workloadTypes = @('#microsoft.graph.servicePrincipal', '#microsoft.graph.agentIdentity')

    Write-Verbose 'Getting the privileged directory roles...'
    # isPrivileged can be filtered on in beta only; CIS.M365.5.3.1 reads the same list.
    $privilegedRoles = @(Invoke-MtGraphRequest -RelativeUri 'roleManagement/directory/roleDefinitions' -ApiVersion beta -Filter 'isPrivileged eq true')
    $roleNames = @{}
    foreach ($role in $privilegedRoles) {
        if ($role.id) { $roleNames[[string]$role.id] = $role.displayName }
        if ($role.templateId) { $roleNames[[string]$role.templateId] = $role.displayName }
    }

    Write-Verbose 'Getting the active role assignments...'
    # With Entra ID P2 or Governance these are roleAssignmentScheduleInstances, which carry endDateTime. Without, they
    # are roleAssignments, which cannot be time-bound.
    $assignments = @((Get-MtDirectoryRoleAssignment -MemberStatus Active -ExpandPrincipal).Assignments | Where-Object { $_ -and $roleNames.ContainsKey([string]$_.roleDefinitionId) })

    $rows = [System.Collections.Generic.List[object]]::new()
    foreach ($assignment in $assignments) {
        $type = [string]$assignment.principal.'@odata.type'
        $role = $roleNames[[string]$assignment.roleDefinitionId]
        $name = @($assignment.principal.displayName, $assignment.principalId) | Where-Object { $_ } | Select-Object -First 1
        # Several service principals can share a display name, and one principal can hold a role at several scopes.
        $scope = if ([string]::IsNullOrEmpty([string]$assignment.directoryScopeId) -or $assignment.directoryScopeId -eq '/') { 'Tenant' } else { [string]$assignment.directoryScopeId }
        if ($workloadTypes -contains $type) {
            $end = if ($assignment.PSObject.Properties['endDateTime']) { $assignment.endDateTime } else { $null }
            $rows.Add([pscustomobject]@{
                    Principal = $name
                    Type      = ($type -replace '^#microsoft\.graph\.', '')
                    ObjectId  = [string]$assignment.principalId
                    AppId     = [string]$assignment.principal.appId
                    Role      = $role
                    Scope     = $scope
                    Finding   = if ($end) { "Time-bound until $end" } else { 'Permanent assignment' }
                    Result    = if ($end) { 'Pass' } else { 'Fail' }
                })
        } elseif ($type -eq '#microsoft.graph.group') {
            try {
                # The v1.0 list of group members does not return service principals, so beta is read.
                $members = @(Invoke-MtGraphRequest -RelativeUri "groups/$($assignment.principalId)/members" -ApiVersion beta -Select 'id,displayName,appId' -ErrorAction Stop)
                foreach ($member in @($members | Where-Object { $workloadTypes -contains [string]$_.'@odata.type' })) {
                    $rows.Add([pscustomobject]@{
                            Principal = @($member.displayName, $member.id) | Where-Object { $_ } | Select-Object -First 1
                            Type      = (([string]$member.'@odata.type') -replace '^#microsoft\.graph\.', '')
                            ObjectId  = [string]$member.id
                            AppId     = [string]$member.appId
                            Role      = $role
                            Scope     = $scope
                            Finding   = "Member of role-assigned group $(Get-MtSafeMarkdown -Text ([string]$name))"
                            Result    = 'Fail'
                        })
                }
            } catch {
                Write-Verbose "Could not read the members of group $($assignment.principalId): $($_.Exception.Message)"
                $rows.Add([pscustomobject]@{ Principal = $name; Type = 'group'; ObjectId = [string]$assignment.principalId; AppId = ''; Role = $role; Scope = $scope; Finding = 'Members could not be read'; Result = 'Investigate' })
            }
        }
    }

    $failing = @($rows | Where-Object { $_.Result -eq 'Fail' })
    $unverified = @($rows | Where-Object { $_.Result -eq 'Investigate' })
    $testResult = $failing.Count -eq 0
    $investigate = $testResult -and $unverified.Count -gt 0

    if ($rows.Count -eq 0) {
        $testResultMarkdown = 'Well done. No workload identity holds a privileged role, directly or through a group.'
    } else {
        $testResultMarkdown = if (-not $testResult) {
            "$($failing.Count) privileged role assignment(s) to workload identities are permanent or come through a group. Make them time-bound with Privileged Identity Management, or remove them.`n`n"
        } elseif ($investigate) {
            "No permanent privileged role assignment to a workload identity was found, but the members of some role-assigned groups could not be read.`n`n"
        } else {
            "Well done. Every privileged role assignment to a workload identity has an end time.`n`n"
        }
        $testResultMarkdown += "| Principal | Type | Object ID | Application ID | Privileged role | Scope | Finding | Result |`n"
        $testResultMarkdown += "| --- | --- | --- | --- | --- | --- | --- | --- |`n"
        foreach ($row in $rows) {
            $icon = switch ($row.Result) { 'Pass' { '✅ Pass' } 'Fail' { '❌ Fail' } default { '🔍 Investigate' } }
            $appId = if ($row.AppId) { $row.AppId } else { '-' }
            $testResultMarkdown += "| $(Get-MtSafeMarkdown $row.Principal) | $($row.Type) | $($row.ObjectId) | $appId | $(Get-MtSafeMarkdown -Text ([string]$row.Role)) | $($row.Scope) | $($row.Finding) | $icon |`n"
        }
    }

    Add-MtTestResultDetail -Result $testResultMarkdown -Investigate:$investigate
    return $testResult
}
