function Test-MtTier0AccessPackageGroup {
    <#
    .SYNOPSIS
    Checks groups used to request, approve or manage access packages that grant Tier 0 access.

    .DESCRIPTION
    Matches package resource scopes to Tier 0 roles and their assigned groups. Checks group subjects
    in assignment policies and delegated administrators of the corresponding catalogs and packages.
    #>
    [MaesterTest(
        Id                 = 'MT.1315',
        Title              = 'Groups used for Tier 0 access package requests, approvals and delegated management should have restricted membership management.',
        Product            = 'entra',
        RelatedProduct     = 'azure',
        Feature            = 'identity-governance',
        Area               = 'privileged-access',
        ResourceType       = 'Group',
        Severity           = 'High',
        UserImpact         = 'Low',
        ImplementationCost = 'Medium',
        Mitre              = 'T1098.003',
        Control            = 'nist-800-53-r5:AC-6(1)',
        Service            = 'Graph',
        License            = ('AAD_PREMIUM_P2', 'Entra_Identity_Governance'),
        Permission         = ('Graph:Scope:Directory.Read.All', 'Graph:Scope:RoleManagement.Read.All', 'Graph:Scope:RoleEligibilitySchedule.Read.Directory', 'Graph:Scope:EntitlementManagement.Read.All'),
        Lifecycle          = 'Preview',
        Author             = 'JeremyFinney-lgtm'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $scope = Get-MtTier0Scope
    $base = 'identityGovernance/entitlementManagement'
    $packages = Invoke-MtGraphRequest -RelativeUri "$base/accessPackages" -ErrorAction Stop `
        -QueryParameters @{ '$expand' = 'catalog,resourceRoleScopes($expand=role,scope)' }
    $managementScopes = @{}
    $references = @(
        foreach ($package in $packages) {
            if (-not $package.id -or $null -eq $package.resourceRoleScopes -or $package.'resourceRoleScopes@odata.nextLink') {
                throw 'Graph did not return complete access package resource scopes.'
            }
            $inScope = $false
            foreach ($grant in $package.resourceRoleScopes) {
                $resource = $grant.scope
                if (-not $resource.originSystem -or -not $resource.originId) {
                    throw "Incomplete resource scope for access package $($package.id)."
                }
                $inScope = switch ($resource.originSystem) {
                    'DirectoryRole' { $scope.DirectoryRoles.ContainsKey($resource.originId) }
                    'AadGroup' { $scope.GroupIds.Contains($resource.originId) }
                    'AzureResources' {
                        $scope.AzureRoot -and $resource.originId -eq $scope.AzureRoot -and
                        $scope.AzureRoles.ContainsKey(($grant.role.originId -split '/')[-1])
                    }
                    default { $false }
                }
                if ($inScope) { break }
            }
            if (-not $inScope) { continue }
            if (-not $package.catalog.id) { throw "Missing catalog for access package $($package.id)." }
            $name = $package.displayName ?? $package.id
            $managementScopes["/AccessPackageCatalog/$($package.catalog.id)"] = $package.catalog.displayName ?? $package.catalog.id
            $managementScopes["/AccessPackage/$($package.id)"] = $name
            $policies = Invoke-MtGraphRequest -RelativeUri "$base/assignmentPolicies" -Filter "accessPackage/id eq '$($package.id)'" -ErrorAction Stop
            foreach ($policy in $policies) {
                Get-MtTier0PackagePolicyGroup -Policy $policy -PackageName $name
            }
        }

        if ($managementScopes.Count) {
            $managementScopes['/'] = 'All catalogs'
            # Built-in IDs from Microsoft Learn's "Delegation and roles in entitlement management".
            $managementRoles = @{
                'ae79f266-94d4-4dab-b730-feca7e132178' = 'Catalog owner'
                '7f480852-ebdc-47d4-87de-0d8498384a83' = 'Access package manager'
                'e2182095-804a-4656-ae11-64734e9b7ae5' = 'Access package assignment manager'
            }
            $assignments = Invoke-MtGraphRequest -RelativeUri 'roleManagement/entitlementManagement/roleAssignments' `
                -QueryParameters @{ '$expand' = 'principal' } -ErrorAction Stop
            foreach ($assignment in $assignments) {
                if (-not $assignment.roleDefinitionId) { throw 'Missing entitlement management role definition.' }
                $role = $managementRoles[$assignment.roleDefinitionId]
                if (-not $role) { continue }
                $scopeId = $assignment.appScopeId ?? $assignment.directoryScopeId
                if (-not $scopeId) { throw "Missing scope for $role." }
                if (-not $managementScopes.ContainsKey($scopeId)) { continue }
                if (-not $assignment.principal) { throw "Missing principal for $role." }
                Get-MtTier0GroupReference -Subjects $assignment.principal -Use "$($managementScopes[$scopeId]): $role"
            }
        }
    )
    return Test-MtTier0GroupProtection -References $references -Coverage $scope.Coverage
}

function Get-MtTier0PackagePolicyGroup {
    <#
    .SYNOPSIS
    Returns configured request and approval groups for one access package assignment policy.
    #>
    [CmdletBinding()]
    param(
        [object] $Policy,
        [string] $PackageName
    )

    $request = $Policy.requestorSettings
    $approval = $Policy.requestApprovalSettings
    if ($Policy.automaticRequestSettings) { return }
    if (-not $request) { throw "Missing request settings for $PackageName." }
    $name = "$PackageName / $($Policy.displayName ?? $Policy.id)"
    $canAdd = $request.enableTargetsToSelfAddAccess -or $request.enableOnBehalfRequestorsToAddAccess
    $canUpdate = $request.enableTargetsToSelfUpdateAccess -or $request.enableOnBehalfRequestorsToUpdateAccess
    if (-not ($canAdd -or $canUpdate)) { return }
    $onBehalf = $request.enableOnBehalfRequestorsToAddAccess -or $request.enableOnBehalfRequestorsToUpdateAccess

    Get-MtTier0GroupReference -Subjects $Policy.specificAllowedTargets -Use "${name}: request eligibility"
    if ($onBehalf) {
        Get-MtTier0GroupReference -Subjects $request.onBehalfRequestors -Use "${name}: on-behalf request"
    }
    if (($canAdd -and $approval.isApprovalRequiredForAdd -isnot [bool]) -or
        ($canUpdate -and $approval.isApprovalRequiredForUpdate -isnot [bool])) {
        throw "Missing approval settings for $name."
    }
    if (-not (($canAdd -and $approval.isApprovalRequiredForAdd) -or ($canUpdate -and $approval.isApprovalRequiredForUpdate))) { return }
    if (-not $approval.stages) { throw "Missing approval stages for $name." }
    $stageNumber = 0
    foreach ($stage in $approval.stages) {
        $stageNumber++
        $use = "${name}: approval stage $stageNumber"
        Get-MtTier0GroupReference -Subjects $stage.primaryApprovers -Use $use
        Get-MtTier0GroupReference -Subjects $stage.fallbackPrimaryApprovers -Use "$use (fallback)"
        if ($stage.isEscalationEnabled) {
            Get-MtTier0GroupReference -Subjects $stage.escalationApprovers -Use "$use (escalation)"
            Get-MtTier0GroupReference -Subjects $stage.fallbackEscalationApprovers -Use "$use (escalation fallback)"
        }
    }
}
