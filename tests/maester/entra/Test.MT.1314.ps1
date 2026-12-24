function Test-MtTier0PimGroup {
    <#
    .SYNOPSIS
    Checks Tier 0 PIM groups and groups nested under active Azure root role assignments.

    .DESCRIPTION
    Checks direct PIM member and owner eligibility and the enabled approval stages of role and group
    activation policies. Only active Azure root RBAC assignments include transitive group membership.
    Individual users are not assessed.
    #>
    [MaesterTest(
        Id                 = 'MT.1314',
        Title              = 'Tier 0 PIM groups and groups nested under active Azure root role assignments should have restricted membership management.',
        Product            = 'entra',
        RelatedProduct     = 'azure',
        Feature            = 'privileged-identity-management',
        Area               = 'privileged-access',
        ResourceType       = 'Group',
        Severity           = 'High',
        UserImpact         = 'Low',
        ImplementationCost = 'Medium',
        Mitre              = 'T1098.003',
        Control            = 'nist-800-53-r5:AC-6(1)',
        Service            = 'Graph',
        License            = ('AAD_PREMIUM_P2', 'Entra_Identity_Governance'),
        Permission         = ('Graph:Scope:Directory.Read.All', 'Graph:Scope:RoleManagement.Read.All', 'Graph:Scope:RoleEligibilitySchedule.Read.Directory', 'Graph:Scope:PrivilegedEligibilitySchedule.Read.AzureADGroup', 'Graph:Scope:RoleManagementPolicy.Read.AzureADGroup'),
        Lifecycle          = 'Preview',
        Author             = 'JeremyFinney-lgtm'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $scope = Get-MtTier0Scope
    $policyRequest = @{
        RelativeUri     = 'policies/roleManagementPolicyAssignments'
        QueryParameters = @{ '$expand' = 'policy($expand=rules)' }
        ErrorAction     = 'Stop'
    }
    $references = @(
        $roles = Invoke-MtGraphRequest @policyRequest -Filter "scopeId eq '/' and scopeType eq 'DirectoryRole'"
        if (-not $roles) { throw 'No Entra role policies were returned.' }
        foreach ($assignment in $roles) {
            $name = $scope.DirectoryRoles[$assignment.roleDefinitionId]
            if ($name) {
                Get-MtTier0PimApprover -Rules $assignment.policy.rules -Name $name
            }
        }

        if ($scope.AzureRoot) {
            foreach ($assignment in Get-MtAzureRoleAssignmentData -Scope $scope.AzureRoot -Collection roleManagementPolicyAssignments) {
                $name = $scope.AzureRoles[($assignment.roleDefinitionId -split '/')[-1]]
                if (-not $name) { continue }
                $rules = $assignment.effectiveRules
                if (-not $rules) {
                    if (-not $assignment.policyId) { throw "Missing Azure role policy for $name." }
                    $policy = Invoke-MtAzureRequest -RelativeUri $assignment.policyId -ApiVersion '2020-10-01' -ErrorAction Stop
                    $rules = $policy.properties.rules
                }
                Get-MtTier0PimApprover -Rules $rules -Name "Azure root $name"
            }
        }

        # Unlike Entra roles, Azure roles can be assigned to groups that cannot use PIM for Groups.
        if ($scope.AzureGroupIds) {
            $targets = @(Invoke-MtGraphRequest -RelativeUri 'groups' -UniqueId $scope.AzureGroupIds -Select id, groupTypes, onPremisesSyncEnabled, isAssignableToRole -ErrorAction Stop)
            if ($targets.Count -ne $scope.AzureGroupIds.Count) { throw 'Could not read all Azure root role groups.' }
            foreach ($target in $targets) {
                if (-not $target.id -or $null -eq $target.groupTypes) { throw 'Incomplete Azure root role group.' }
                $dynamic = $target.groupTypes -contains 'DynamicMembership'
                if ($target.onPremisesSyncEnabled -or $dynamic) {
                    $null = $scope.GroupIds.Remove($target.id)
                }

                # Synced groups cannot use PIM for Groups but can still contain groups with active Azure access.
                if (-not $scope.ActiveAzureGroupIds.Contains($target.id) -or $dynamic -or
                    $target.isAssignableToRole -or $target.groupTypes -contains 'Unified') { continue }

                $request = @{
                    RelativeUri     = "groups/$($target.id)/transitiveMembers/microsoft.graph.group"
                    Select          = 'id'
                    QueryParameters = @{ '$count' = 'true'; '$top' = '999' }
                    ErrorAction     = 'Stop'
                }
                foreach ($nested in Invoke-MtGraphRequest @request) {
                    if (-not $nested.id) { throw "Missing nested group ID for Azure root role group $($target.id)." }
                    [pscustomobject]@{ GroupId = $nested.id; Use = "Nested member of active Azure root role group $($target.id)" }
                }
            }
        }
        foreach ($groupId in $scope.GroupIds) {
            $eligibility = Invoke-MtGraphRequest -RelativeUri 'identityGovernance/privilegedAccess/group/eligibilityScheduleInstances' `
                -Filter "groupId eq '$groupId'" -QueryParameters @{ '$expand' = 'principal' } -ErrorAction Stop
            foreach ($instance in $eligibility) {
                if ($instance.memberType -eq 'group') { continue }
                if ($instance.accessId -notin 'member', 'owner' -or -not $instance.principal) {
                    throw "Incomplete PIM eligibility for group $groupId."
                }
                Get-MtTier0GroupReference -Subjects $instance.principal -Use "Eligible $($instance.accessId) of $groupId"
            }

            $policies = Invoke-MtGraphRequest @policyRequest -Filter "scopeId eq '$groupId' and scopeType eq 'Group'"
            foreach ($assignment in $policies) {
                if ($assignment.roleDefinitionId -notin 'member', 'owner') { continue }
                Get-MtTier0PimApprover -Rules $assignment.policy.rules -Name "$groupId ($($assignment.roleDefinitionId))"
            }
        }
    )
    return Test-MtTier0GroupProtection -References $references -Coverage $scope.Coverage
}

function Get-MtTier0PimApprover {
    <#
    .SYNOPSIS
    Reads group approvers from the activation rule shared by Graph and Azure PIM policies.
    #>
    [CmdletBinding()]
    param(
        [object[]] $Rules,
        [string] $Name
    )

    $rule = $Rules | Where-Object { $_.id -eq 'Approval_EndUser_Assignment' }
    $settings = $rule.setting
    if ($settings.isApprovalRequired -isnot [bool]) { throw "Missing PIM activation approval settings for $Name." }
    if (-not $settings.isApprovalRequired) { return }
    if (-not $settings.approvalStages) { throw "Missing PIM approval stages for $Name." }
    $stageNumber = 0
    foreach ($stage in $settings.approvalStages) {
        $stageNumber++
        $use = "$Name activation approval, stage $stageNumber"
        Get-MtTier0GroupReference -Subjects $stage.primaryApprovers -Use $use
        if ($stage.isEscalationEnabled) {
            Get-MtTier0GroupReference -Subjects $stage.escalationApprovers -Use "$use (escalation)"
        }
    }
}
