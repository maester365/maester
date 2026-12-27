BeforeAll {
    Import-Module "$PSScriptRoot\..\..\Maester.psd1" -Force
    $script:stubs = @()
    foreach ($command in 'Get-AzContext', 'Invoke-AzRestMethod') {
        if (-not (Get-Command $command -ErrorAction SilentlyContinue)) {
            $null = New-Item "function:global:$command" -Value { param($Method, $Path) }
            $script:stubs += $command
        }
    }
}

AfterAll {
    foreach ($command in $script:stubs) { Remove-Item "function:global:$command" }
}

Describe 'Tier 0 group protection' {
    BeforeEach {
        InModuleScope Maester {
            Mock Add-MtTestResultDetail {}
            Mock Get-MtDirectoryRoleAssignment { @{ EligibleChecked = $true; Assignments = @() } }
            Mock Get-MtTenantContext { @{ TenantId = 'tenant'; Services = @{ Azure = $false } } }
            Mock Get-AzContext { @{ Tenant = @{ Id = 'tenant' } } }
            Mock Invoke-MtGraphRequest { throw "Unexpected Graph request: $RelativeUri" }
            Mock Invoke-MtAzureRequest { throw "Unexpected Azure request: $RelativeUri" }
            Mock Get-MtEntitlementManagementData { throw "Unexpected entitlement request: $Resource" }
        }
    }

    It 'Checks direct active and eligible Azure root role groups without querying unsupported PIM group types' {
        InModuleScope Maester {
            Mock Get-MtTenantContext { @{ TenantId = 'tenant'; Services = @{ Azure = $true } } }
            Mock Invoke-MtAzureRequest {
                $root = '/providers/Microsoft.Management/managementGroups/tenant'
                $role = '/providers/Microsoft.Authorization/roleDefinitions/8e3af657-a8ff-443c-a75c-2fe8c4bcb635'
                $ids = switch ($RelativeUri) {
                    "$root/providers/Microsoft.Authorization/roleAssignments" {
                        'active', 'synced', 'dynamic', 'unified', 'mail', 'rmau', 'role-assignable'
                    }
                    "$root/providers/Microsoft.Authorization/roleEligibilityScheduleInstances" {
                        'eligible'
                    }
                    "$root/providers/Microsoft.Authorization/roleManagementPolicyAssignments" { @() }
                    default { throw "Unexpected Azure request: $RelativeUri" }
                }
                @{ value = @($ids | ForEach-Object {
                            @{ properties = @{
                                    scope            = $root
                                    roleDefinitionId = $role
                                    principalType    = 'Group'
                                    principalId      = $_
                                } }
                        }) }
            }
            Mock Invoke-MtGraphRequest {
                foreach ($id in $UniqueId) {
                    $group = @{
                        id                     = $id
                        displayName            = "Group $id"
                        visibility             = 'Private'
                        groupTypes             = @()
                        onPremisesSyncEnabled  = $false
                        securityEnabled        = $true
                        mailEnabled            = $false
                        isAssignableToRole     = $false
                        isManagementRestricted = $false
                    }
                    switch ($id) {
                        'synced' { $group.onPremisesSyncEnabled = $true }
                        'dynamic' { $group.groupTypes = @('DynamicMembership') }
                        'unified' {
                            $group.groupTypes = @('Unified')
                            $group.mailEnabled = $true
                        }
                        'mail' { $group.mailEnabled = $true }
                        'rmau' {
                            $group.isManagementRestricted = $true
                            $group.visibility = 'Public'
                        }
                        'role-assignable' { $group.isAssignableToRole = $true }
                    }
                    $group
                }
            } -ParameterFilter { $RelativeUri -eq 'groups' }
            Mock Invoke-MtGraphRequest { @() } -ParameterFilter {
                $RelativeUri -eq 'identityGovernance/privilegedAccess/group/eligibilityScheduleInstances'
            }
            Mock Invoke-MtGraphRequest { @() } -ParameterFilter {
                $RelativeUri -like 'groups/*/transitiveMembers/microsoft.graph.group'
            }
            Mock Invoke-MtGraphRequest {
                if ($Filter -like "*scopeType eq 'DirectoryRole'") { @(@{ roleDefinitionId = 'unrelated' }) }
                else { @() }
            } -ParameterFilter { $RelativeUri -eq 'policies/roleManagementPolicyAssignments' }

            Test-MtTier0PimGroup | Should -BeFalse
            Should -Invoke Invoke-MtGraphRequest -Times 4 -Exactly -ParameterFilter {
                $RelativeUri -eq 'identityGovernance/privilegedAccess/group/eligibilityScheduleInstances'
            }
            Should -Not -Invoke Invoke-MtGraphRequest -ParameterFilter {
                $RelativeUri -eq 'identityGovernance/privilegedAccess/group/eligibilityScheduleInstances' -and
                $Filter -match 'synced|dynamic|mail|rmau'
            }
            Should -Invoke Add-MtTestResultDetail -ParameterFilter {
                $Result -match 'Active Azure root Owner' -and
                $Result -match 'Eligible Azure root Owner' -and
                $Result -match '\[Group unified\]' -and
                $Result -match 'Public visibility permits self-service membership'
            }
        }
    }

    It 'Includes Azure role assignments made at root scope' {
        InModuleScope Maester {
            Mock Get-MtTenantContext { @{ TenantId = 'tenant'; Services = @{ Azure = $true } } }
            Mock Invoke-MtAzureRequest {
                if ($RelativeUri -like '*/roleAssignments') {
                    @{
                        value = @(@{
                                properties = @{
                                    scope            = '/'
                                    roleDefinitionId = '/providers/Microsoft.Authorization/roleDefinitions/18d7d88d-d35e-4fb5-a5c3-7773c20a72d9'
                                    principalType    = 'Group'
                                    principalId      = 'elevated'
                                }
                            })
                    }
                } else {
                    @{ value = @() }
                }
            }
            Mock Invoke-MtGraphRequest {
                @{
                    id = 'elevated'; displayName = 'Elevated group'; visibility = 'Private'; groupTypes = @()
                    onPremisesSyncEnabled = $false; securityEnabled = $true; mailEnabled = $false
                    isAssignableToRole = $false; isManagementRestricted = $false
                }
            } -ParameterFilter { $RelativeUri -eq 'groups' }
            Mock Invoke-MtGraphRequest { @() } -ParameterFilter {
                $RelativeUri -eq 'identityGovernance/privilegedAccess/group/eligibilityScheduleInstances' -or
                $RelativeUri -like 'groups/*/transitiveMembers/microsoft.graph.group'
            }
            Mock Invoke-MtGraphRequest {
                if ($Filter -like "*scopeType eq 'DirectoryRole'") {
                    @(@{ roleDefinitionId = 'unrelated' })
                } else {
                    @()
                }
            } -ParameterFilter { $RelativeUri -eq 'policies/roleManagementPolicyAssignments' }

            Test-MtTier0PimGroup | Should -BeFalse
            Should -Invoke Invoke-MtAzureRequest -Times 1 -Exactly -ParameterFilter {
                $RelativeUri -like '*/roleAssignments' -and $Filter -eq 'atScope()'
            }
            Should -Invoke Add-MtTestResultDetail -ParameterFilter {
                $Result -match 'Active Azure root User Access Administrator' -and
                $Result -match '\[Elevated group\]'
            }
        }
    }

    It 'Filters Entra role assignments to the directory root and skips deleted principals' {
        InModuleScope Maester {
            $root = @{
                principalId      = 'root'
                directoryScopeId = '/'
                principal        = @{ '@odata.type' = '#microsoft.graph.group'; id = 'root' }
            }
            $application = @{
                principalId      = 'application'
                directoryScopeId = '/applications/app'
                principal        = @{ '@odata.type' = '#microsoft.graph.group'; id = 'application' }
            }
            $deleted = @{ principalId = 'deleted'; directoryScopeId = '/'; principal = $null }
            Mock Get-MtDirectoryRoleAssignment {
                @{ EligibleChecked = $true; Assignments = @($root, $application, $deleted) }
            }
            Mock Invoke-MtGraphRequest {
                @{
                    id = 'root'; displayName = 'Root RAG'; visibility = 'Private'; groupTypes = @()
                    onPremisesSyncEnabled = $false; securityEnabled = $true; mailEnabled = $false
                    isAssignableToRole = $true; isManagementRestricted = $false
                }
            } -ParameterFilter { $RelativeUri -eq 'groups' }
            Mock Invoke-MtGraphRequest { @() } -ParameterFilter {
                $RelativeUri -eq 'identityGovernance/privilegedAccess/group/eligibilityScheduleInstances'
            }

            $scope = Get-MtTier0Scope
            $scope.GroupIds | Should -Contain 'root'
            $scope.GroupIds | Should -Not -Contain 'application'
            $scope.GroupIds | Should -Not -Contain 'deleted'
        }
    }

    It 'Keeps eligible PIM groups in the Tier 0 scope for access package resource matching' {
        InModuleScope Maester {
            Mock Get-MtDirectoryRoleAssignment {
                @{
                    EligibleChecked = $true
                    Assignments = @(@{
                            principalId      = 'rag'
                            directoryScopeId = '/'
                            principal        = @{ '@odata.type' = '#microsoft.graph.group'; id = 'rag' }
                        })
                }
            }
            Mock Invoke-MtGraphRequest {
                @{
                    id = 'rag'; displayName = 'Tier 0 RAG'; visibility = 'Private'; groupTypes = @()
                    onPremisesSyncEnabled = $false; securityEnabled = $true; mailEnabled = $false
                    isAssignableToRole = $true; isManagementRestricted = $false
                }
            } -ParameterFilter { $RelativeUri -eq 'groups' }
            Mock Invoke-MtGraphRequest {
                @{
                    memberType = 'direct'
                    accessId   = 'member'
                    principal  = @{ '@odata.type' = '#microsoft.graph.group'; id = 'eligible-group' }
                }
            } -ParameterFilter {
                $RelativeUri -eq 'identityGovernance/privilegedAccess/group/eligibilityScheduleInstances'
            }

            $scope = Get-MtTier0Scope
            $scope.GroupIds | Should -Contain 'rag'
            $scope.GroupIds | Should -Contain 'eligible-group'
        }
    }

    It 'Reports direct Azure groups with their role and nested groups with the parent display name' {
        InModuleScope Maester {
            Mock Get-MtTenantContext { @{ TenantId = 'tenant'; Services = @{ Azure = $true } } }
            Mock Invoke-MtAzureRequest {
                $root = '/providers/Microsoft.Management/managementGroups/tenant'
                $active = $RelativeUri -like '*/roleAssignments'
                @{ value = @(
                        @{
                            properties = @{
                                scope = $root
                                roleDefinitionId = '/providers/Microsoft.Authorization/roleDefinitions/f58310d9-a9f6-439a-9e8d-f62e7b41a168'
                                principalType = 'Group'
                                principalId = if ($active) { 'parent' } else { 'eligible' }
                            }
                        }
                    ) }
            } -ParameterFilter { $RelativeUri -notlike '*/roleManagementPolicyAssignments' }
            Mock Invoke-MtAzureRequest { @{ value = @() } } -ParameterFilter {
                $RelativeUri -like '*/roleManagementPolicyAssignments'
            }
            Mock Invoke-MtGraphRequest {
                foreach ($id in $UniqueId) {
                    @{
                        id = $id; displayName = if ($id -eq 'parent') { 'Parent group' } else { "Group $id" }
                        visibility = 'Private'; groupTypes = @(); onPremisesSyncEnabled = $false
                        securityEnabled = $true; mailEnabled = $false; isAssignableToRole = $false
                        isManagementRestricted = $id -in 'parent', 'protected'
                    }
                }
            } -ParameterFilter { $RelativeUri -eq 'groups' }
            Mock Invoke-MtGraphRequest { @() } -ParameterFilter {
                $RelativeUri -eq 'identityGovernance/privilegedAccess/group/eligibilityScheduleInstances'
            }
            Mock Invoke-MtGraphRequest {
                @{ id = 'protected' }
                @{ id = 'unprotected' }
            } -ParameterFilter { $RelativeUri -eq 'groups/parent/transitiveMembers/microsoft.graph.group' }
            Mock Invoke-MtGraphRequest {
                if ($Filter -like "*scopeType eq 'DirectoryRole'") {
                    @(@{ roleDefinitionId = 'unrelated' })
                } else {
                    @()
                }
            } -ParameterFilter {
                $RelativeUri -eq 'policies/roleManagementPolicyAssignments'
            }

            Test-MtTier0PimGroup | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter {
                $Result -match 'Eligible Azure root Role Based Access Control Administrator' -and
                $Result -match 'Nested member of active Azure root role group Parent group' -and
                $Result -match '\[Group unprotected\]' -and $Result -notmatch '\[Group protected\]'
            }
        }
    }

    It 'Checks root PIM approver groups from the next ARM page without treating users as groups' {
        InModuleScope Maester {
            Mock Get-MtTenantContext { @{ TenantId = 'tenant'; Services = @{ Azure = $true } } }
            Mock Invoke-MtAzureRequest { @{ value = @() } }
            Mock Invoke-MtAzureRequest {
                @{ value = @(); nextLink = 'https://management.azure.com/next?token=page2' }
            } -ParameterFilter { $RelativeUri -like '*/roleManagementPolicyAssignments' }
            Mock Invoke-AzRestMethod {
                $stage = @{ primaryApprovers = @(@{ userType = 'User'; id = 'user' }, @{ userType = 'Group'; id = 'reviewers' }) }
                $rule = @{ id = 'Approval_EndUser_Assignment'; setting = @{ isApprovalRequired = $true; approvalStages = @($stage) } }
                $properties = @{
                    scope            = '/providers/Microsoft.Management/managementGroups/tenant'
                    roleDefinitionId = '/providers/Microsoft.Authorization/roleDefinitions/18d7d88d-d35e-4fb5-a5c3-7773c20a72d9'
                    effectiveRules   = @($rule)
                }
                @{ StatusCode = 200; Content = @{ value = @(@{ properties = $properties }) } | ConvertTo-Json -Depth 12 }
            }
            Mock Invoke-MtGraphRequest {
                @{ roleDefinitionId = 'unrelated' }
            } -ParameterFilter { $RelativeUri -like '*/roleManagementPolicyAssignments' }
            Mock Invoke-MtGraphRequest {
                @{ id = 'reviewers'; displayName = 'Reviewers'; visibility = 'Private'; groupTypes = @('Unified')
                    mailEnabled = $true; securityEnabled = $false; isManagementRestricted = $false }
            } -ParameterFilter { $RelativeUri -eq 'groups' }

            Test-MtTier0PimGroup | Should -BeFalse
            Should -Invoke Invoke-AzRestMethod -Times 1 -Exactly -ParameterFilter { $Path -eq '/next?token=page2' }
            Should -Invoke Add-MtTestResultDetail -ParameterFilter {
                $Result -match 'Azure root User Access Administrator' -and $Result -match 'does not support an RMAU'
            }
        }
    }

    It 'Keeps the Entra results and says Azure was not assessed when Azure denies reading <Denied>' -ForEach @(
        @{ Denied = 'roleAssignments' }
        @{ Denied = 'roleEligibilityScheduleInstances' }
    ) {
        InModuleScope Maester -Parameters @{ Denied = $Denied } {
            param($Denied)
            Mock Get-MtTenantContext { @{ TenantId = 'tenant'; Services = @{ Azure = $true } } }
            Mock Invoke-MtAzureRequest {
                # Invoke-MtAzureRequest returns nothing when Azure answers 401 or 403.
                if ($RelativeUri -like "*/$Denied") { return $null }
                @{ value = @(@{ properties = @{
                                scope            = '/providers/Microsoft.Management/managementGroups/tenant'
                                roleDefinitionId = '/providers/Microsoft.Authorization/roleDefinitions/8e3af657-a8ff-443c-a75c-2fe8c4bcb635'
                                principalType    = 'Group'
                                principalId      = 'azure-group'
                            } }) }
            }
            Mock Get-MtDirectoryRoleAssignment {
                @{ EligibleChecked = $true; Assignments = @(@{
                            principalId = 'rag'; directoryScopeId = '/'
                            principal   = @{ '@odata.type' = '#microsoft.graph.group'; id = 'rag' }
                        }) }
            }
            Mock Invoke-MtGraphRequest {
                foreach ($id in $UniqueId) {
                    @{
                        id = $id; displayName = "Group $id"; visibility = 'Private'; groupTypes = @()
                        onPremisesSyncEnabled = $false; securityEnabled = $true; mailEnabled = $false
                        isAssignableToRole = $id -eq 'rag'; isManagementRestricted = $false
                    }
                }
            } -ParameterFilter { $RelativeUri -eq 'groups' }
            Mock Invoke-MtGraphRequest {
                @{
                    memberType = 'direct'; accessId = 'member'
                    principal  = @{ '@odata.type' = '#microsoft.graph.group'; id = 'unprotected' }
                }
            } -ParameterFilter {
                $RelativeUri -eq 'identityGovernance/privilegedAccess/group/eligibilityScheduleInstances'
            }
            Mock Invoke-MtGraphRequest {
                if ($Filter -like "*scopeType eq 'DirectoryRole'") { @(@{ roleDefinitionId = 'unrelated' }) } else { @() }
            } -ParameterFilter { $RelativeUri -eq 'policies/roleManagementPolicyAssignments' }

            Test-MtTier0PimGroup | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter {
                $Result -match '\[Group unprotected\]' -and $Result -notmatch 'azure-group' -and
                $Result -match 'Entra ID only\. Azure was not assessed because the account cannot read role assignments'
            }
            Should -Not -Invoke Invoke-MtAzureRequest -ParameterFilter {
                $RelativeUri -like '*/roleManagementPolicyAssignments'
            }
        }
    }

    It 'Says the Azure approvers were not assessed when Azure denies reading <Denied>' -ForEach @(
        @{ Denied = 'the role policies' }
        @{ Denied = 'the rules of a role policy' }
        @{ Denied = 'the next page of role policies' }
    ) {
        InModuleScope Maester -Parameters @{ Denied = $Denied } {
            param($Denied)
            Mock Get-MtTenantContext { @{ TenantId = 'tenant'; Services = @{ Azure = $true } } }
            Mock Invoke-MtAzureRequest { @{ value = @() } }
            Mock Invoke-MtAzureRequest { $null } -ParameterFilter { $RelativeUri -eq '/policies/owner' }
            Mock Invoke-MtAzureRequest {
                switch ($Denied) {
                    'the role policies' { $null }
                    'the next page of role policies' {
                        @{ value = @(); nextLink = 'https://management.azure.com/next?token=page2' }
                    }
                    default {
                        @{ value = @(@{ properties = @{
                                        scope            = '/providers/Microsoft.Management/managementGroups/tenant'
                                        roleDefinitionId = '/providers/Microsoft.Authorization/roleDefinitions/8e3af657-a8ff-443c-a75c-2fe8c4bcb635'
                                        policyId         = '/policies/owner'
                                    } }) }
                    }
                }
            } -ParameterFilter { $RelativeUri -like '*/roleManagementPolicyAssignments' }
            Mock Invoke-AzRestMethod { @{ StatusCode = 403; Content = '{}' } }
            Mock Invoke-MtGraphRequest { @{ roleDefinitionId = 'unrelated' } } -ParameterFilter {
                $RelativeUri -eq 'policies/roleManagementPolicyAssignments'
            }

            Test-MtTier0PimGroup | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter {
                $SkippedBecause -eq 'NotApplicable' -and $Result -match 'Checked Entra ID' -and
                $Result -match 'Azure role activation approvers were not assessed'
            }
        }
    }

    It 'Still stops on an Azure failure that is not a missing permission' {
        InModuleScope Maester {
            Mock Get-MtTenantContext { @{ TenantId = 'tenant'; Services = @{ Azure = $true } } }
            Mock Invoke-MtAzureRequest { @{ error = @{ code = 'InternalServerError' } } }
            { Test-MtTier0PimGroup } | Should -Throw '*Could not read Azure roleAssignments*'
        }
    }

    It 'Does not fail a Graph-only run because a stale Azure context is present' {
        InModuleScope Maester {
            Mock Get-MtTenantContext { @{ TenantId = 'tenant'; Services = @{ Azure = $true } } }
            Mock Get-AzContext { @{ Tenant = @{ Id = 'other-tenant' } } }
            $scope = Get-MtTier0Scope
            $scope.AzureRoot | Should -BeNullOrEmpty
            $scope.Coverage | Should -Match 'not for the Graph tenant'
            Should -Not -Invoke Invoke-MtAzureRequest
        }
    }

    It 'Checks groups for a Tier 0 catalog resource without an existing Tier 0 package' {
        InModuleScope Maester {
            $groupIds = [System.Collections.Generic.HashSet[string]]::new()
            $null = $groupIds.Add('tier0')
            Mock Get-MtTier0Scope {
                @{
                    DirectoryRoles = @{}; GroupIds = $groupIds; Coverage = 'Entra ID'
                }
            }
            Mock Invoke-MtGraphRequest { @() } -ParameterFilter {
                $RelativeUri -eq 'identityGovernance/entitlementManagement/accessPackages'
            }
            Mock Invoke-MtGraphRequest {
                @{ id = 'catalog'; displayName = 'Tier 0 Catalog' }
            } -ParameterFilter {
                $RelativeUri -eq 'identityGovernance/entitlementManagement/catalogs'
            }
            Mock Get-MtEntitlementManagementData {
                @{ catalog = @(@{ originSystem = 'AadGroup'; originId = 'tier0' }) }
            } -ParameterFilter { $Resource -eq 'CatalogResource' }
            Mock Invoke-MtGraphRequest {
                @{
                    appScopeId = ''
                    directoryScopeId = '/AccessPackageCatalog/catalog'
                    roleDefinitionId = 'ae79f266-94d4-4dab-b730-feca7e132178'
                    principal = @{ '@odata.type' = '#microsoft.graph.group'; id = 'owner-group' }
                }
                @{
                    appScopeId = '/AccessPackage/other'
                    directoryScopeId = $null
                    roleDefinitionId = 'e2182095-804a-4656-ae11-64734e9b7ae5'
                    principal = $null
                }
                @{
                    appScopeId = '/AccessPackageCatalog/catalog'
                    directoryScopeId = $null
                    roleDefinitionId = 'e2182095-804a-4656-ae11-64734e9b7ae5'
                    principal = @{ '@odata.type' = '#microsoft.graph.group'; id = 'assignment-manager' }
                }
            } -ParameterFilter {
                $RelativeUri -eq 'roleManagement/entitlementManagement/roleAssignments'
            }
            Mock Invoke-MtGraphRequest {
                @{
                    id = 'owner-group'; displayName = 'Catalog owners'; visibility = 'Private'; groupTypes = @()
                    onPremisesSyncEnabled = $false; securityEnabled = $true; mailEnabled = $false
                    isAssignableToRole = $false; isManagementRestricted = $false
                }
            } -ParameterFilter { $RelativeUri -eq 'groups' }

            Test-MtTier0AccessPackageGroup | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter {
                $Result -match 'Tier 0 Catalog' -and $Result -match 'Catalog owner' -and
                $Result -match '\[Catalog owners\]'
            }
            Should -Not -Invoke Invoke-MtGraphRequest -ParameterFilter {
                $RelativeUri -eq 'groups' -and $UniqueId -contains 'assignment-manager'
            }
        }
    }

    It 'Pages package resource scopes and checks indirect Tier 0 group grants' {
        InModuleScope Maester {
            $groupIds = [System.Collections.Generic.HashSet[string]]::new()
            $null = $groupIds.Add('nested')
            $null = $groupIds.Add('eligible-group')
            Mock Get-MtTier0Scope { @{ DirectoryRoles = @{}; GroupIds = $groupIds; Coverage = 'Entra ID' } }
            Mock Invoke-MtGraphRequest {
                @{ id = 'package'; displayName = 'Tier 0 package' }
            } -ParameterFilter {
                $RelativeUri -eq 'identityGovernance/entitlementManagement/accessPackages' -and
                $Select -notcontains 'catalogId'
            }
            Mock Invoke-MtGraphRequest {
                $detail = [pscustomobject]@{
                    id = 'package'
                    catalog = @{ id = 'catalog'; displayName = 'Catalog' }
                    resourceRoleScopes = @(
                        @{ scope = @{ originSystem = 'AzureResources'; originId = 'unsupported'; role = $null } }
                    )
                }
                $detail | Add-Member NoteProperty 'resourceRoleScopes@odata.nextLink' `
                    'https://graph.microsoft.com/v1.0/identityGovernance/entitlementManagement/accessPackages/package/resourceRoleScopes?$skiptoken=next'
                $detail
            } -ParameterFilter {
                $RelativeUri -like '*/accessPackages/*' -and
                $QueryParameters['$expand'] -match '^catalog,resourceRoleScopes'
            }
            Mock Invoke-MtGraphRequest {
                @{ scope = @{ originSystem = 'AadGroup'; originId = 'nested' } }
                @{ scope = @{ originSystem = 'AadGroup'; originId = 'eligible-group' } }
            } -ParameterFilter { $RelativeUri -like '*/resourceRoleScopes?*' }
            Mock Invoke-MtGraphRequest {
                @{ id = 'catalog'; displayName = 'Catalog' }
            } -ParameterFilter {
                $RelativeUri -eq 'identityGovernance/entitlementManagement/catalogs'
            }
            Mock Get-MtEntitlementManagementData { @{ catalog = @() } } -ParameterFilter {
                $Resource -eq 'CatalogResource'
            }
            Mock Invoke-MtGraphRequest {
                @{
                    id = 'policy'; allowedTargetScope = 'specificDirectoryUsers'
                    requestorSettings = @{
                        enableTargetsToSelfAddAccess = $true
                        enableOnBehalfRequestorsToAddAccess = $false
                    }
                    specificAllowedTargets = @(
                        @{ '@odata.type' = '#microsoft.graph.groupMembers'; groupId = 'requesters' }
                    )
                    requestApprovalSettings = $null
                }
            } -ParameterFilter {
                $RelativeUri -eq 'identityGovernance/entitlementManagement/assignmentPolicies'
            }
            Mock Invoke-MtGraphRequest { @() } -ParameterFilter {
                $RelativeUri -eq 'roleManagement/entitlementManagement/roleAssignments'
            }
            Mock Invoke-MtGraphRequest {
                @{
                    id = 'requesters'; displayName = 'Requesters'; visibility = 'Private'; groupTypes = @()
                    onPremisesSyncEnabled = $false; securityEnabled = $true; mailEnabled = $false
                    isAssignableToRole = $false; isManagementRestricted = $false
                }
            } -ParameterFilter { $RelativeUri -eq 'groups' }

            Test-MtTier0AccessPackageGroup | Should -BeFalse
            Should -Invoke Invoke-MtGraphRequest -Times 1 -Exactly -ParameterFilter {
                $RelativeUri -like '*/resourceRoleScopes?*'
            }
            Should -Invoke Invoke-MtGraphRequest -Times 1 -Exactly -ParameterFilter {
                $RelativeUri -eq 'identityGovernance/entitlementManagement/accessPackages' -and
                $Select -notcontains 'catalogId'
            }
            Should -Invoke Add-MtTestResultDetail -ParameterFilter {
                $Result -match 'Tier 0 package / policy' -and $Result -match 'request eligibility'
            }
        }
    }

    It 'Ignores stale request target entries outside a specific target scope' {
        InModuleScope Maester {
            $policy = @{
                id = 'policy'
                allowedTargetScope = 'allDirectoryUsers'
                requestorSettings = @{ enableTargetsToSelfAddAccess = $true }
                specificAllowedTargets = @(
                    @{ '@odata.type' = '#microsoft.graph.groupMembers'; groupId = 'stale' }
                )
                requestApprovalSettings = $null
            }

            @(Get-MtTier0PackagePolicyGroup -Policy $policy -PackageName 'Package') | Should -BeNullOrEmpty
        }
    }

    It 'Skips stale group objects without hiding an unprotected live group' {
        InModuleScope Maester {
            Mock Invoke-MtGraphRequest {
                @{ id = 'live'; displayName = 'Live'; visibility = 'Private'; groupTypes = @()
                    onPremisesSyncEnabled = $false; securityEnabled = $true; mailEnabled = $false
                    isAssignableToRole = $false; isManagementRestricted = $false }
            }
            $references = @(
                [pscustomobject]@{ GroupId = 'live'; Use = 'request' }
                [pscustomobject]@{ GroupId = 'deleted'; Use = 'approval' }
            )

            Test-MtTier0GroupProtection -References $references -Coverage 'Entra' | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter {
                $Result -match '\[Live\]' -and $Result -notmatch 'deleted' -and
                $GraphObjectType -eq 'Groups' -and $GraphObjects.id -contains 'live'
            }
        }
    }

    It 'Skips when all referenced groups have been deleted' {
        InModuleScope Maester {
            Mock Invoke-MtGraphRequest { throw '404 Not Found: groups/deleted' } -ParameterFilter {
                $RelativeUri -eq 'groups'
            }
            $references = @([pscustomobject]@{ GroupId = 'deleted'; Use = 'request' })

            Test-MtTier0GroupProtection -References $references -Coverage 'Entra' | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ParameterFilter {
                $SkippedBecause -eq 'NotApplicable'
            }
        }
    }

    It 'Still fails when group protection data is denied' {
        InModuleScope Maester {
            Mock Invoke-MtGraphRequest { throw '403 Forbidden: groups/denied' }
            $references = @([pscustomobject]@{ GroupId = 'denied'; Use = 'request' })
            { Test-MtTier0GroupProtection -References $references -Coverage 'Entra' } |
                Should -Throw '*403 Forbidden*'
        }
    }

    It 'Does not pass if a nested membership page cannot be read' {
        InModuleScope Maester {
            Mock Get-MtTenantContext { @{ TenantId = 'tenant'; Services = @{ Azure = $true } } }
            $root = '/providers/Microsoft.Management/managementGroups/tenant'
            Mock Invoke-MtAzureRequest {
                if ($RelativeUri -like '*/roleAssignments') {
                    @{
                        value = @(@{ properties = @{
                                    scope = $root
                                    roleDefinitionId = '/providers/Microsoft.Authorization/roleDefinitions/8e3af657-a8ff-443c-a75c-2fe8c4bcb635'
                                    principalType = 'Group'
                                    principalId = 'active'
                                } })
                    }
                } else {
                    @{ value = @() }
                }
            }
            Mock Invoke-MtGraphRequest {
                @{
                    id = 'active'; displayName = 'Active'; visibility = 'Private'; groupTypes = @()
                    onPremisesSyncEnabled = $false; securityEnabled = $true; mailEnabled = $false
                    isAssignableToRole = $false; isManagementRestricted = $true
                }
            } -ParameterFilter { $RelativeUri -eq 'groups' }
            Mock Invoke-MtGraphRequest { @() } -ParameterFilter {
                $RelativeUri -eq 'identityGovernance/privilegedAccess/group/eligibilityScheduleInstances'
            }
            Mock Invoke-MtGraphRequest {
                throw 'Membership page denied'
            } -ParameterFilter { $RelativeUri -like '*/transitiveMembers/*' }
            Mock Invoke-MtGraphRequest { @{ roleDefinitionId = 'unrelated' } } -ParameterFilter {
                $RelativeUri -eq 'policies/roleManagementPolicyAssignments'
            }

            { Test-MtTier0PimGroup } | Should -Throw '*Membership page denied*'
            Should -Not -Invoke Add-MtTestResultDetail
        }
    }
}
