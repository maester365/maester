BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
    . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
    Use-MtModuleFunction -Name @(
        'Test-MtEntitlementManagementDeletedGroups'
        'Test-MtEntitlementManagementInactivePolicies'
        'Test-MtEntitlementManagementOrphanedResources'
    )

    $script:GraphRequest = (Get-Command Invoke-MtGraphRequest).ScriptBlock
    $script:BaselinePath = "$PSScriptRoot/../fixtures/entitlement-management/baseline.json"

    function New-MtEntitlementFixture {
        param(
            [int] $PackageCount,
            [int] $CatalogCount,
            [int] $GroupCount,
            [int] $DeletedCount,
            [int] $DeletedReferences,
            [int] $InactiveCount
        )

        $Catalogs = for ($Index = 0; $Index -lt $CatalogCount; $Index++) {
            @{ id = "catalog-$Index"; displayName = "Catalog [$Index]" }
        }
        $Packages = for ($Index = 0; $Index -lt $PackageCount; $Index++) {
            $CatalogIndex = if ($PackageCount -gt $CatalogCount * 2) { $Index % $CatalogCount } else { 0 }
            @{ id = "package-$Index"; displayName = "Package [$Index]"; catalogId = $Catalogs[$CatalogIndex].id }
        }

        $CatalogResources = @{}
        foreach ($Catalog in $Catalogs) {
            $CatalogResources[$Catalog.id] = [System.Collections.Generic.List[object]]::new()
        }

        $Policies = @{}
        $Scopes = @{}
        $Approvers = @{}
        for ($Index = 0; $Index -lt $PackageCount; $Index++) {
            $PackageId = $Packages[$Index].id
            $Approvers[$PackageId] = [System.Collections.Generic.List[object]]::new()
            $Scopes[$PackageId] = [System.Collections.Generic.List[object]]::new()
            $Policies[$PackageId] = @([pscustomobject]@{
                    id                      = "policy-$Index"
                    displayName             = "Policy $Index"
                    requestorSettings       = @{
                        acceptRequests = $Index -ge $InactiveCount
                        scopeType      = if ($Index -eq 0) { 'NoSubjects' } else { 'AllExistingDirectorySubjects' }
                    }
                    requestApprovalSettings = @{ approvalStages = @(@{ primaryApprovers = $Approvers[$PackageId] }) }
                })
        }

        $Groups = @{}
        $DeletedGroups = @{}
        for ($Index = 0; $Index -lt $GroupCount; $Index++) {
            $GroupId = 'group-{0:D3}' -f $Index
            $CatalogId = $Catalogs[$Index % $CatalogCount].id
            $CatalogResources[$CatalogId].Add(@{
                    originId    = $GroupId
                    displayName = "Catalog group $Index"
                    originSystem = 'AadGroup'
                })

            if ($Index -ge $DeletedCount) {
                $Groups[$GroupId] = @{ id = $GroupId; displayName = "Active group $Index" }
            } elseif ($Index -lt [Math]::Max(2, [int]($DeletedCount / 2))) {
                $DeletedGroups[$GroupId] = @{ id = $GroupId; displayName = "Recycle bin group $Index" }
            }
        }

        for ($Index = 0; $Index -lt $DeletedReferences - $DeletedCount; $Index++) {
            $GroupIndex = $Index % $DeletedCount
            $GroupId = 'group-{0:D3}' -f $GroupIndex
            $PackageId = $Packages[$Index % $PackageCount].id
            if ($GroupIndex % 3 -eq 0) {
                $Approvers[$PackageId].Add(@{ '@odata.type' = '#microsoft.graph.groupMembers'; groupId = $GroupId })
            } else {
                $Scopes[$PackageId].Add(@{
                        accessPackageResourceScope = @{
                            originSystem = 'AadGroup'
                            originId = $GroupId
                            displayName = "Package group $GroupIndex"
                        }
                    })
            }
        }

        $FirstPackageId = $Packages[0].id
        $ActiveGroupId = 'group-{0:D3}' -f $DeletedCount
        $Approvers[$FirstPackageId].Add(@{ '@odata.type' = '#microsoft.graph.groupMembers'; groupId = $ActiveGroupId })
        $Approvers[$FirstPackageId].Add(@{ '@odata.type' = '#microsoft.graph.singleUser'; userId = 'ignored-user' })
        foreach ($Resource in @(
                @{ originId = $ActiveGroupId; originSystem = 'AadGroup'; displayName = 'Also an approver' }
                @{ originId = 'application-1'; originSystem = 'Application'; displayName = 'Assigned app' }
            )) {
            $Scopes[$FirstPackageId].Add(@{ accessPackageResourceScope = $Resource })
        }
        $CatalogResources[$Catalogs[0].id].Add(@{ originId = 'application-1'; resourceType = 'Application'; displayName = 'Assigned app' })
        $CatalogResources[$Catalogs[0].id].Add(@{ originId = 'application-2'; resourceType = 'Application'; displayName = 'Unused app' })

        @{
            Packages = $Packages
            Catalogs = $Catalogs
            Policies = $Policies
            Scopes = $Scopes
            CatalogResources = $CatalogResources
            Groups = $Groups
            DeletedGroups = $DeletedGroups
        }
    }

    function Get-MtEntitlementFixtureResponse {
        param([string] $RelativeUri)

        switch -Regex ($RelativeUri) {
            '^identityGovernance/entitlementManagement/accessPackages$' {
                return @{ status = 200; body = @{ value = @($script:Tenant.Packages) } }
            }
            '^identityGovernance/entitlementManagement/accessPackages/([^/]+)/assignmentPolicies$' {
                return @{ status = 200; body = @{ value = $script:Tenant.Policies[$Matches[1]] } }
            }
            '^identityGovernance/entitlementManagement/accessPackageAssignmentPolicies\?\$filter=accessPackage/id eq ''([^'']+)''$' {
                return @{ status = 200; body = @{ value = $script:Tenant.Policies[$Matches[1]] } }
            }
            '^identityGovernance/entitlementManagement/accessPackages/([^/]+)/accessPackageResourceRoleScopes\?\$expand=(accessPackageResourceRole,)?accessPackageResourceScope$' {
                return @{ status = 200; body = @{ value = $script:Tenant.Scopes[$Matches[1]].ToArray() } }
            }
            '^identityGovernance/entitlementManagement/accessPackageCatalogs$' {
                return @{ status = 200; body = @{ value = @($script:Tenant.Catalogs) } }
            }
            '^identityGovernance/entitlementManagement/accessPackageCatalogs/([^/]+)/accessPackageResources$' {
                return @{ status = 200; body = @{ value = $script:Tenant.CatalogResources[$Matches[1]].ToArray() } }
            }
            '^groups/([^/]+)$' {
                if ($script:Tenant.Groups.ContainsKey($Matches[1])) {
                    return @{ status = 200; body = $script:Tenant.Groups[$Matches[1]] }
                }
                return @{ status = 404 }
            }
            '^directory/deletedItems/([^/]+)$' {
                if ($script:Tenant.DeletedGroups.ContainsKey($Matches[1])) {
                    return @{ status = 200; body = $script:Tenant.DeletedGroups[$Matches[1]] }
                }
                return @{ status = 404 }
            }
            default { throw "Unexpected Graph request: $RelativeUri" }
        }
    }
}

Describe 'Entitlement management check parity' {
    BeforeEach {
        Clear-MtGraphCache
        $script:Requests = [System.Collections.Generic.List[string]]::new()
        $script:Details = [System.Collections.Generic.List[string]]::new()
        $script:UnexpectedRequests = [System.Collections.Generic.List[string]]::new()
        $script:FailedBatchUri = $null

        Mock -ModuleName Maester Add-MtTestResultDetail { $script:Details.Add($Result) }
        Mock -ModuleName Maester Get-MgContext { @{ Environment = 'Global'; TenantId = 'mock-tenant' } }
        Mock -ModuleName Maester Get-MgEnvironment { @{ GraphEndpoint = 'https://graph.microsoft.com/' } }
        # Pass through the real request and cache code so assertions count Graph HTTP exchanges.
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            & $script:GraphRequest -RelativeUri $RelativeUri -ApiVersion $ApiVersion -ErrorAction Stop
        }
        Mock -ModuleName Maester Invoke-MgGraphRequest {
            $Request = [uri]::UnescapeDataString(([string]$Uri -replace '^/?beta/', '')).Replace('+', ' ')
            $script:Requests.Add($Request)
            try {
                if ($Request -eq '$batch') {
                    $Batch = ConvertFrom-Json -InputObject $Body
                    if ($Batch.requests.Count -gt 20) { throw 'Batch exceeds the limit of 20 requests.' }
                    $Responses = foreach ($Item in $Batch.requests) {
                        $Url = [uri]::UnescapeDataString($Item.url.TrimStart('/')).Replace('+', ' ')
                        $Response = if ($Url -eq $script:FailedBatchUri) {
                            @{ status = 403 }
                        } else {
                            Get-MtEntitlementFixtureResponse $Url
                        }
                        $Response.id = $Item.id
                        $Response
                    }
                    return @{ responses = @($Responses) }
                }
                $Response = Get-MtEntitlementFixtureResponse $Request
            } catch {
                $script:UnexpectedRequests.Add($_.Exception.Message)
                throw
            }
            if ($Response.status -eq 404) { throw "404 Not Found: $Request" }
            return $Response.body
        }
    }

    It 'matches 3.0.0 on the <Name> fixture' -ForEach @(
        @{
            Name = 'small'
            BatchedCalls = @(7, 0, 0)
            Shape = @{
                PackageCount = 3; CatalogCount = 2; GroupCount = 6
                DeletedCount = 3; DeletedReferences = 8; InactiveCount = 2
            }
        }
        @{
            Name = 'large tenant'
            BatchedCalls = @(49, 0, 0)
            Shape = @{
                PackageCount = 60; CatalogCount = 9; GroupCount = 600
                DeletedCount = 192; DeletedReferences = 441; InactiveCount = 6
            }
        }
    ) {
        $script:Tenant = New-MtEntitlementFixture @Shape
        $Checks = @(
            'Test-MtEntitlementManagementDeletedGroups'
            'Test-MtEntitlementManagementInactivePolicies'
            'Test-MtEntitlementManagementOrphanedResources'
        )
        $Actual = for ($Index = 0; $Index -lt $Checks.Count; $Index++) {
            $Start = $script:Requests.Count
            $Result = & $Checks[$Index]
            $script:Details.Count | Should -Be ($Index + 1)
            $Markdown = $script:Details[$Index]
            $Digest = if ($Name -eq 'large tenant') {
                [Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData([System.Text.Encoding]::UTF8.GetBytes($Markdown)))
            }
            @{
                result = $Result
                markdown = if ($Digest) { $Digest } else { $Markdown }
                calls = $script:Requests.Count - $Start
            }
        }
        $script:UnexpectedRequests | Should -BeNullOrEmpty

        $Expected = (Get-Content $script:BaselinePath -Raw | ConvertFrom-Json -AsHashtable)[$Name]
        for ($Index = 0; $Index -lt $Checks.Count; $Index++) {
            $Actual[$Index].result | Should -Be $Expected[$Index].result -Because $Checks[$Index]
            $Actual[$Index].markdown | Should -BeExactly $Expected[$Index].markdown -Because $Checks[$Index]
            $Actual[$Index].calls | Should -Be $BatchedCalls[$Index] -Because (
                '{0} made {1} calls before batching' -f $Checks[$Index], $Expected[$Index].calls
            )
        }
    }

    It 'preserves healthy results when there are no packages or catalogs' {
        $script:Tenant = @{ Packages = @(); Catalogs = @() }

        Test-MtEntitlementManagementDeletedGroups | Should -BeTrue
        Test-MtEntitlementManagementInactivePolicies | Should -BeTrue
        Test-MtEntitlementManagementOrphanedResources | Should -BeTrue

        $script:Details[0] | Should -BeExactly '✅ No access packages found in the tenant.'
        $script:Details[1] | Should -BeExactly $script:Details[0]
        $script:Details[2] | Should -BeExactly '✅ No access package catalogs found in the tenant.'
        $script:Requests.Count | Should -Be 2
        $script:UnexpectedRequests | Should -BeNullOrEmpty
    }

    It 'can evaluate policies and resources before the deleted-groups check' {
        $script:Tenant = New-MtEntitlementFixture -PackageCount 3 -CatalogCount 2 -GroupCount 6 -DeletedCount 3 -DeletedReferences 8 -InactiveCount 2
        $Expected = (Get-Content $script:BaselinePath -Raw | ConvertFrom-Json -AsHashtable).small

        Test-MtEntitlementManagementInactivePolicies | Should -Be $Expected[1].result
        $script:Requests.Count | Should -Be 2
        Test-MtEntitlementManagementOrphanedResources | Should -Be $Expected[2].result
        $script:Requests.Count | Should -Be 5
        Test-MtEntitlementManagementDeletedGroups | Should -Be $Expected[0].result
        $script:Requests.Count | Should -Be 7

        $script:Details[0] | Should -BeExactly $Expected[1].markdown
        $script:Details[1] | Should -BeExactly $Expected[2].markdown
        $script:Details[2] | Should -BeExactly $Expected[0].markdown
        $script:UnexpectedRequests | Should -BeNullOrEmpty
    }

    It 'does not look up or report a group reference that has no group ID' {
        # Graph's beta policies name the group of a groupMembers approver in id, not in groupId. A lookup built
        # from the missing groupId would be groups/ with no ID, which is every group in the tenant. The same goes
        # for a group resource of a catalog that has no originId.
        $script:Tenant = New-MtEntitlementFixture -PackageCount 3 -CatalogCount 2 -GroupCount 6 -DeletedCount 3 -DeletedReferences 8 -InactiveCount 2
        $Approvers = $script:Tenant.Policies['package-1'][0].requestApprovalSettings.approvalStages[0].primaryApprovers
        $Approvers.Add(@{ '@odata.type' = '#microsoft.graph.groupMembers'; id = 'group-000'; description = 'Approvers'; isBackup = $false })
        $script:Tenant.CatalogResources['catalog-1'].Add(@{ originSystem = 'AadGroup'; displayName = 'Group without an origin' })
        $Expected = (Get-Content $script:BaselinePath -Raw | ConvertFrom-Json -AsHashtable).small[0]

        Test-MtEntitlementManagementDeletedGroups | Should -Be $Expected.result
        $script:Details[0] | Should -BeExactly $Expected.markdown
        $script:Requests | Should -Not -Contain 'groups/'
        $script:Requests.Count | Should -Be 7
        $script:UnexpectedRequests | Should -BeNullOrEmpty
    }

    It 'recovers from one group lookup failing in a batch' {
        $script:Tenant = New-MtEntitlementFixture -PackageCount 3 -CatalogCount 2 -GroupCount 6 -DeletedCount 3 -DeletedReferences 8 -InactiveCount 2
        $script:FailedBatchUri = 'groups/group-003'
        $Expected = (Get-Content $script:BaselinePath -Raw | ConvertFrom-Json -AsHashtable).small[0]

        Test-MtEntitlementManagementDeletedGroups | Should -Be $Expected.result
        $script:Details[0] | Should -BeExactly $Expected.markdown
        $script:Requests.Count | Should -Be 8
        $script:Requests | Should -Contain $script:FailedBatchUri
        $script:UnexpectedRequests | Should -BeNullOrEmpty
    }
}
