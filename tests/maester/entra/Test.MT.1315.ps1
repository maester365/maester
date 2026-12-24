function Test-MtTier0AccessPackageGroup {
    <#
    .SYNOPSIS
    Detects unprotected groups controlling Tier 0 access packages or catalogs that enable Tier 0 privilege escalation.

    .DESCRIPTION
    Checks whether a compromised Tier 1 administrator or group owner could escalate to Tier 0 by
    modifying unprotected groups used for Tier 0 access package request eligibility, on-behalf
    requests, approval stages, or delegated Entitlement Management roles (Catalog owner, Access
    package manager, and Access package assignment manager).
    #>
    [MaesterTest(
        Id                 = 'MT.1315',
        Title              = 'Groups controlling Tier 0 access packages and catalogs should be protected against Tier 0 privilege escalation.',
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
        Permission         = ('Graph:Scope:Directory.Read.All', 'Graph:Scope:RoleManagement.Read.All', 'Graph:Scope:PrivilegedEligibilitySchedule.Read.AzureADGroup', 'Graph:Scope:EntitlementManagement.Read.All'),
        Lifecycle          = 'Preview',
        Author             = 'JeremyFinney-lgtm'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $scope = Get-MtTier0Scope
    $base = 'identityGovernance/entitlementManagement'
    $packages = @(Invoke-MtGraphRequest -RelativeUri "$base/accessPackages" `
            -Select id, displayName -ErrorAction Stop)
    $packageDetails = [System.Collections.Generic.List[object]]::new()
    $detailUris = @($packages.id | Where-Object { $_ } | ForEach-Object { "$base/accessPackages/$_" })
    if ($detailUris.Count) {
        try {
            $details = @(Invoke-MtGraphRequest -RelativeUri $detailUris -ErrorAction Stop `
                    -QueryParameters @{ '$expand' = 'catalog,resourceRoleScopes($expand=role,scope)' })
        } catch {
            if (Test-MtGraphNotFoundError -ErrorRecord $_) { $details = @() } else { throw }
        }
        foreach ($detail in $details) {
            if (-not $detail.id) { throw 'Graph returned an incomplete access package.' }
            if ($null -eq $detail.resourceRoleScopes) {
                throw "Graph did not return resource role scopes for access package $($detail.id)."
            }
            $resourceRoleScopes = @($detail.resourceRoleScopes)
            if ($detail.'resourceRoleScopes@odata.nextLink') {
                $nextUri = [uri] $detail.'resourceRoleScopes@odata.nextLink'
                $versionPrefix = '/v1.0/'
                if (-not $nextUri.AbsolutePath.StartsWith($versionPrefix, [StringComparison]::OrdinalIgnoreCase)) {
                    throw "Unexpected access package resource scope continuation: $($nextUri.AbsoluteUri)"
                }
                $relativeUri = $nextUri.AbsolutePath.Substring($versionPrefix.Length) + $nextUri.Query
                $resourceRoleScopes += @(Invoke-MtGraphRequest -RelativeUri $relativeUri -ApiVersion v1.0 `
                        -ErrorAction Stop)
            }
            $null = $packageDetails.Add([pscustomobject]@{
                    Id                 = $detail.id
                    CatalogId          = $detail.catalogId ?? $detail.catalog.id
                    ResourceRoleScopes = $resourceRoleScopes
                })
        }
    }
    $packageById = @{}
    foreach ($package in $packageDetails) { $packageById[$package.Id] = $package }

    $catalogs = @(Invoke-MtGraphRequest -RelativeUri "$base/catalogs" `
            -Select id, displayName -ErrorAction Stop)
    $catalogById = @{}
    foreach ($catalog in $catalogs) {
        if (-not $catalog.id) { throw 'Graph returned an incomplete access package catalog.' }
        $catalogById[$catalog.id] = $catalog
    }

    $managementScopes = @{}
    $tier0PackageCatalogs = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $hasTier0Package = $false
    $references = @(
        $catalogResourcesById = Get-MtEntitlementManagementData `
            -Id @($catalogs.id | Where-Object { $_ }) -Resource CatalogResource -ThrowUnlessNotFound
        foreach ($catalog in $catalogs) {
            $catalogResources = @($catalogResourcesById[$catalog.id])
            foreach ($resource in $catalogResources) {
                if (-not $resource.originSystem -or -not $resource.originId) {
                    throw "Incomplete resource in catalog $($catalog.id)."
                }
                $inScope = switch ($resource.originSystem) {
                    'DirectoryRole' { $scope.DirectoryRoles.ContainsKey($resource.originId) }
                    'AadGroup' { $scope.GroupIds.Contains($resource.originId) }
                    default { $false }
                }
                if ($inScope) {
                    $managementScopes["/AccessPackageCatalog/$($catalog.id)"] =
                        $catalog.displayName ?? $catalog.id
                    break
                }
            }
        }

        foreach ($package in $packages) {
            if (-not $package.id) { throw 'Graph returned an incomplete access package.' }
            $detail = $packageById[$package.id]
            if (-not $detail) { continue }
            $inScope = $false
            foreach ($grant in $detail.ResourceRoleScopes) {
                $resource = $grant.scope
                if (-not $resource -or -not $resource.originSystem -or -not $resource.originId) {
                    throw "Incomplete resource scope for access package $($package.id)."
                }
                $inScope = switch ($resource.originSystem) {
                    'DirectoryRole' { $scope.DirectoryRoles.ContainsKey($resource.originId) }
                    'AadGroup' { $scope.GroupIds.Contains($resource.originId) }
                    default { $false }
                }
                if ($inScope) { break }
            }
            if (-not $inScope) { continue }
            $catalogId = $detail.CatalogId
            if (-not $catalogId) { throw "Missing catalog for access package $($package.id)." }
            $catalog = $catalogById[$catalogId]
            $catalogName = $catalog.displayName ?? $catalogId
            $name = $package.displayName ?? $package.id
            $managementScopes["/AccessPackageCatalog/$catalogId"] = $catalogName
            $managementScopes["/AccessPackage/$($package.id)"] = $name
            $null = $tier0PackageCatalogs.Add($catalogId)
            $hasTier0Package = $true
            $policies = Invoke-MtGraphRequest -RelativeUri "$base/assignmentPolicies" `
                -Filter "accessPackage/id eq '$($package.id)'" -ErrorAction Stop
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
                $scopeId = if ([string]::IsNullOrWhiteSpace($assignment.appScopeId)) {
                    $assignment.directoryScopeId
                } else {
                    $assignment.appScopeId
                }
                if (-not $scopeId) { throw "Missing scope for $role." }
                if (-not $managementScopes.ContainsKey($scopeId)) { continue }
                if ($role -eq 'Access package assignment manager') {
                    $assignmentCatalogId = if ($scopeId -like '/AccessPackageCatalog/*') {
                        ($scopeId -split '/')[-1]
                    }
                    if (($scopeId -eq '/' -and -not $hasTier0Package) -or
                        ($assignmentCatalogId -and -not $tier0PackageCatalogs.Contains($assignmentCatalogId))) {
                        continue
                    }
                }
                if (-not $assignment.principal) { continue }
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

    if ($Policy.allowedTargetScope -in 'specificDirectoryUsers', 'specificDirectoryServicePrincipals') {
        Get-MtTier0GroupReference -Subjects $Policy.specificAllowedTargets -Use "${name}: request eligibility"
    }
    if ($onBehalf) {
        Get-MtTier0GroupReference -Subjects $request.onBehalfRequestors -Use "${name}: on-behalf request"
    }
    if (-not $approval) { return }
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
