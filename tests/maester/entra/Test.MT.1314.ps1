function Test-MtTier0PimGroup {
    <#
    .SYNOPSIS
    Detects unprotected groups in Tier 0 PIM and Azure root role paths that enable Tier 0 privilege escalation.

    .DESCRIPTION
    Checks whether a compromised Tier 1 administrator or group owner could escalate to Tier 0 by
    modifying unprotected groups eligible as members or owners of Tier 0 PIM groups, groups used to
    approve Tier 0 PIM activations, or groups assigned to (or nested under active) Azure tenant root
    role assignments. Individual users are not assessed.
    #>
    [MaesterTest(
        Id                 = 'MT.1314',
        Title              = 'Groups in Tier 0 PIM and Azure root role paths should be protected against Tier 0 privilege escalation.',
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
        Permission         = ('Graph:Scope:Directory.Read.All', 'Graph:Scope:RoleManagement.Read.All', 'Graph:Scope:PrivilegedEligibilitySchedule.Read.AzureADGroup', 'Graph:Scope:RoleManagementPolicy.Read.AzureADGroup'),
        Lifecycle          = 'Preview',
        Author             = 'JeremyFinney-lgtm',
        Contributor        = 'julien-ly'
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
            # Collected before it is returned, so a denied read never leaves half of the Azure approvers.
            try {
                $azureApprovers = @(
                    foreach ($assignment in Get-MtAzureRoleAssignmentData -Scope $scope.AzureRoot `
                            -Collection roleManagementPolicyAssignments -IncludeInheritedRoot) {
                        $name = $scope.AzureRoles[($assignment.roleDefinitionId -split '/')[-1]]
                        if (-not $name) { continue }
                        $rules = $assignment.effectiveRules
                        if (-not $rules) {
                            if (-not $assignment.policyId) { throw "Missing Azure role policy for $name." }
                            $policy = Invoke-MtAzureRequest -RelativeUri $assignment.policyId -ApiVersion '2020-10-01' -ErrorAction Stop
                            # Invoke-MtAzureRequest returns nothing when Azure answers 401 or 403.
                            if ($null -eq $policy) {
                                throw [System.UnauthorizedAccessException]::new("The account cannot read the Azure role policy for $name.")
                            }
                            $rules = $policy.properties.rules
                        }
                        Get-MtTier0PimApprover -Rules $rules -Name "Azure root $name"
                    }
                )
                $azureApprovers
            } catch [System.UnauthorizedAccessException] {
                Write-Verbose $_.Exception.Message
                $scope.Coverage += ' Azure role activation approvers were not assessed because the account cannot read the Azure role policies.'
            }
        }

        foreach ($groupId in $scope.AzureGroupIds) {
            if (-not $scope.GroupsById.ContainsKey($groupId)) { continue }
            foreach ($use in $scope.AzureGroupUses[$groupId]) {
                [pscustomobject]@{ GroupId = $groupId; Use = $use }
            }
        }
        $scope.NestedAzureGroupReferences
        foreach ($groupId in $scope.PimGroupIds) {
            $group = $scope.GroupsById[$groupId]
            $groupName = $group.displayName ?? $groupId
            foreach ($instance in $scope.PimGroupEligibility[$groupId]) {
                if (-not $instance.principal) { continue }
                Get-MtTier0GroupReference -Subjects $instance.principal `
                    -Use "Eligible $($instance.accessId) of $groupName"
            }

            $policies = Invoke-MtGraphRequest @policyRequest -Filter "scopeId eq '$groupId' and scopeType eq 'Group'"
            foreach ($assignment in $policies) {
                if ($assignment.roleDefinitionId -notin 'member', 'owner') { continue }
                Get-MtTier0PimApprover -Rules $assignment.policy.rules `
                    -Name "$groupName ($($assignment.roleDefinitionId))"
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
