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
            Mock Get-MtTenantContext { @{ TenantId = 'tenant'; Services = @{ Azure = $true } } }
            Mock Get-AzContext { @{ Tenant = @{ Id = 'tenant' } } }
            Mock Invoke-MtGraphRequest { throw "Unexpected Graph request: $RelativeUri" }
            Mock Invoke-MtAzureRequest { throw "Unexpected Azure request: $RelativeUri" }
        }
    }

    It 'Checks direct and group grants at the Azure root but not child or inherited grants' {
        InModuleScope Maester {
            Mock Invoke-MtAzureRequest {
                $root = '/providers/Microsoft.Management/managementGroups/tenant'
                $role = '/providers/Microsoft.Authorization/roleDefinitions/8e3af657-a8ff-443c-a75c-2fe8c4bcb635'
                $active = $RelativeUri -like '*/roleAssignments'
                @{ value = @(
                        @{ properties = @{ scope = '/'; roleDefinitionId = $role; principalType = 'Group'; principalId = 'inherited' } }
                        @{ properties = @{ scope = $root; roleDefinitionId = $role; principalType = 'Group'; principalId = if ($active) { 'active' } else { 'eligible' } } }
                    ) }
            }
            Mock Invoke-MtGraphRequest {
                $root = '/providers/Microsoft.Management/managementGroups/tenant'
                $role = @{ originId = '/providers/Microsoft.Authorization/roleDefinitions/8e3af657-a8ff-443c-a75c-2fe8c4bcb635' }
                foreach ($id in 'active', 'eligible', 'inherited', 'root', 'child') {
                    $scope = if ($id -in 'root', 'child') {
                        @{ originSystem = 'AzureResources'; originId = if ($id -eq 'root') { $root } else { '/subscriptions/child' } }
                    } else {
                        @{ originSystem = 'AadGroup'; originId = $id }
                    }
                    @{ id = $id; catalog = @{ id = 'catalog' }; resourceRoleScopes = @(@{ scope = $scope; role = $role }) }
                }
            } -ParameterFilter { $RelativeUri -like '*/accessPackages' }
            Mock Invoke-MtGraphRequest {
                @{
                    id                      = 'policy'
                    requestorSettings       = @{ enableTargetsToSelfAddAccess = $true }
                    requestApprovalSettings = @{ isApprovalRequiredForAdd = $false }
                    specificAllowedTargets  = @(@{ '@odata.type' = '#microsoft.graph.groupMembers'; groupId = 'requesters' })
                }
            } -ParameterFilter { $RelativeUri -like '*/assignmentPolicies' }
            Mock Invoke-MtGraphRequest { @() } -ParameterFilter { $RelativeUri -like '*/roleAssignments' }
            Mock Invoke-MtGraphRequest {
                @{ id = 'requesters'; groupTypes = @(); mailEnabled = $false; securityEnabled = $true; isManagementRestricted = $true; onPremisesSyncEnabled = $true }
            } -ParameterFilter { $RelativeUri -eq 'groups' }

            Test-MtTier0AccessPackageGroup | Should -BeFalse
            Should -Invoke Invoke-MtGraphRequest -Exactly -Times 3 -ParameterFilter { $RelativeUri -like '*/assignmentPolicies' }
            Should -Invoke Add-MtTestResultDetail -ParameterFilter {
                $Result -match 'Synchronized from on-premises' -and $Result -match 'active / policy' -and
                $Result -match 'eligible / policy' -and $Result -match 'root / policy' -and $Result -notmatch 'child|inherited'
            }
        }
    }

    It 'Checks root PIM approver groups from the next ARM page without treating users as groups' {
        InModuleScope Maester {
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
                @{ id = 'reviewers'; groupTypes = @('Unified'); mailEnabled = $true; securityEnabled = $false }
            } -ParameterFilter { $RelativeUri -eq 'groups' -and $UniqueId.Count -eq 1 -and $UniqueId -contains 'reviewers' }

            Test-MtTier0PimGroup | Should -BeFalse
            Should -Invoke Invoke-AzRestMethod -Times 1 -Exactly -ParameterFilter { $Path -eq '/next?token=page2' }
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'Azure root User Access Administrator' -and $Result -match 'does not support an RMAU' }
        }
    }

    It 'Does not report a pass if Azure denies an assignment read' {
        InModuleScope Maester {
            Mock Invoke-MtAzureRequest { $null }
            { Test-MtTier0PimGroup } | Should -Throw '*Could not read Azure roleAssignments*'
        }
    }

    It 'Skips user-only packages and ignores disabled escalation and unrelated catalog delegation' {
        InModuleScope Maester {
            Mock Get-MtTenantContext { @{ Services = @{ Azure = $false } } }
            Mock Invoke-MtGraphRequest {
                $scope = @{ originSystem = 'DirectoryRole'; originId = (Get-MtRoleInfo -RoleName SecurityAdministrator).Id }
                @{ id = 'package'; catalog = @{ id = 'one' }; resourceRoleScopes = @(@{ scope = $scope }) }
            } -ParameterFilter { $RelativeUri -like '*/accessPackages' }
            Mock Invoke-MtGraphRequest {
                $stage = @{
                    primaryApprovers    = @(@{ '@odata.type' = '#microsoft.graph.singleUser'; userId = 'user' })
                    isEscalationEnabled = $false
                    escalationApprovers = @(@{ '@odata.type' = '#microsoft.graph.groupMembers'; groupId = 'disabled' })
                }
                @{ id = 'policy'; requestorSettings = @{ enableTargetsToSelfAddAccess = $true }; requestApprovalSettings = @{ isApprovalRequiredForAdd = $true; stages = @($stage) } }
            } -ParameterFilter { $RelativeUri -like '*/assignmentPolicies' }
            Mock Invoke-MtGraphRequest {
                @{ appScopeId = '/AccessPackageCatalog/two'; roleDefinitionId = 'ae79f266-94d4-4dab-b730-feca7e132178'; principal = @{ '@odata.type' = '#microsoft.graph.group'; id = 'unrelated' } }
            } -ParameterFilter { $RelativeUri -like '*/roleAssignments' }

            Test-MtTier0AccessPackageGroup | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $SkippedBecause -eq 'NotApplicable' -and $Result -match 'Azure was not assessed' }
            Should -Not -Invoke Invoke-MtAzureRequest
        }
    }

    It 'Does not treat an omitted batch item as a protected group' {
        InModuleScope Maester {
            Mock Invoke-MtGraphRequest {
                @{ id = 'one'; groupTypes = @(); mailEnabled = $false; securityEnabled = $true; isAssignableToRole = $true }
            }
            $references = @([pscustomobject]@{ GroupId = 'one'; Use = 'approval' }, [pscustomobject]@{ GroupId = 'two'; Use = 'eligibility' })
            { Test-MtTier0GroupProtection -References $references -Coverage 'Entra' } | Should -Throw '*Could not read group two*'
        }
    }
}
