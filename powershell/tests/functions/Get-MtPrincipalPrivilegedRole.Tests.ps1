BeforeAll {
    Import-Module $PSScriptRoot/../../Maester.psd1 -Force
    . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
    Use-MtModuleFunction -Name Get-MtPrincipalPrivilegedRole
}

Describe 'Get-MtPrincipalPrivilegedRole' -Tag 'Unit' {
    BeforeEach {
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            return @(
                [pscustomobject]@{ id = 'role-ga'; displayName = 'Global Administrator' },
                [pscustomobject]@{ id = 'role-dr'; displayName = 'Directory Readers' }
            )
        } -ParameterFilter { $RelativeUri -eq 'roleManagement/directory/roleDefinitions' }

        Mock -ModuleName Maester Get-MtRoleInfo {
            return [pscustomobject]@{ IsPrivileged = ($RoleName -eq 'GlobalAdministrator') }
        }

        # No role-assignable groups unless a test adds them.
        Mock -ModuleName Maester Invoke-MtGraphRequest { return @() } -ParameterFilter { $RelativeUri -eq 'groups' }
        Mock -ModuleName Maester Get-MtGroupMember { return @() }
    }

    It 'returns an active privileged role held by a requested principal' {
        Mock -ModuleName Maester Get-MtDirectoryRoleAssignment {
            return [pscustomobject]@{
                Assignments     = @([pscustomobject]@{ principalId = 'p-1'; roleDefinitionId = 'role-ga'; AssignmentType = 'Active' })
                EligibleChecked = $true
            }
        }

        $result = Get-MtPrincipalPrivilegedRole -PrincipalId 'p-1'

        @($result.RolesByPrincipal['p-1']) | Should -Be @('Global Administrator')
        $result.EligibleChecked | Should -BeTrue
    }

    It 'marks a PIM-eligible privileged role as eligible' {
        Mock -ModuleName Maester Get-MtDirectoryRoleAssignment {
            return [pscustomobject]@{
                Assignments     = @([pscustomobject]@{ principalId = 'p-1'; roleDefinitionId = 'role-ga'; AssignmentType = 'Eligible' })
                EligibleChecked = $true
            }
        }

        $result = Get-MtPrincipalPrivilegedRole -PrincipalId 'p-1'

        @($result.RolesByPrincipal['p-1']) | Should -Be @('Global Administrator (eligible)')
    }

    It 'ignores principals that were not requested, even when they hold a privileged role' {
        Mock -ModuleName Maester Get-MtDirectoryRoleAssignment {
            return [pscustomobject]@{
                Assignments     = @(
                    [pscustomobject]@{ principalId = 'p-1'; roleDefinitionId = 'role-ga'; AssignmentType = 'Active' },
                    [pscustomobject]@{ principalId = 'someone-else'; roleDefinitionId = 'role-ga'; AssignmentType = 'Active' }
                )
                EligibleChecked = $true
            }
        }

        $result = Get-MtPrincipalPrivilegedRole -PrincipalId 'p-1'

        @($result.RolesByPrincipal.Keys) | Should -Be @('p-1')
    }

    It 'ignores a role that is not privileged' {
        Mock -ModuleName Maester Get-MtDirectoryRoleAssignment {
            return [pscustomobject]@{
                Assignments     = @([pscustomobject]@{ principalId = 'p-1'; roleDefinitionId = 'role-dr'; AssignmentType = 'Active' })
                EligibleChecked = $true
            }
        }

        $result = Get-MtPrincipalPrivilegedRole -PrincipalId 'p-1'

        $result.RolesByPrincipal.Count | Should -Be 0
    }

    It 'reports when PIM-eligible assignments were not checked' {
        Mock -ModuleName Maester Get-MtDirectoryRoleAssignment {
            return [pscustomobject]@{ Assignments = @(); EligibleChecked = $false }
        }

        $result = Get-MtPrincipalPrivilegedRole -PrincipalId 'p-1'

        $result.EligibleChecked | Should -BeFalse
    }

    It 'lets a failure to read role assignments throw, so the caller can report it' {
        Mock -ModuleName Maester Get-MtDirectoryRoleAssignment { throw '403 Forbidden' }

        { Get-MtPrincipalPrivilegedRole -PrincipalId 'p-1' } | Should -Throw '*403*'
    }

    Context 'Roles assigned to a role-assignable group' {
        BeforeEach {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                return @([pscustomobject]@{ id = 'fa4efa4e-0000-4000-8000-000000000001'; displayName = 'Tier 0 Admins' })
            } -ParameterFilter { $RelativeUri -eq 'groups' -and $Filter -eq 'isAssignableToRole eq true' }
            Mock -ModuleName Maester Get-MtGroupMember {
                return @(
                    [pscustomobject]@{ '@odata.type' = '#microsoft.graph.user'; id = 'p-1' },
                    [pscustomobject]@{ '@odata.type' = '#microsoft.graph.user'; id = 'not-requested' }
                )
            } -ParameterFilter { $GroupId -eq 'fa4efa4e-0000-4000-8000-000000000001' }
        }

        It 'returns a privileged role held through a role-assignable group the principal is a member of' {
            Mock -ModuleName Maester Get-MtDirectoryRoleAssignment {
                return [pscustomobject]@{
                    Assignments     = @([pscustomobject]@{ principalId = 'fa4efa4e-0000-4000-8000-000000000001'; roleDefinitionId = 'role-ga'; AssignmentType = 'Active' })
                    EligibleChecked = $true
                }
            }

            $result = Get-MtPrincipalPrivilegedRole -PrincipalId 'p-1'

            @($result.RolesByPrincipal['p-1']) | Should -Be @('Global Administrator via group Tier 0 Admins')
            @($result.RolesByPrincipal.Keys) | Should -Be @('p-1')
            $result.GroupsChecked | Should -BeTrue
        }

        It 'marks a role the group is eligible for as eligible' {
            Mock -ModuleName Maester Get-MtDirectoryRoleAssignment {
                return [pscustomobject]@{
                    Assignments     = @([pscustomobject]@{ principalId = 'fa4efa4e-0000-4000-8000-000000000001'; roleDefinitionId = 'role-ga'; AssignmentType = 'Eligible' })
                    EligibleChecked = $true
                }
            }

            $result = Get-MtPrincipalPrivilegedRole -PrincipalId 'p-1'

            @($result.RolesByPrincipal['p-1']) | Should -Be @('Global Administrator (eligible) via group Tier 0 Admins')
        }

        It 'returns both a direct role and a role held through a group' {
            Mock -ModuleName Maester Get-MtDirectoryRoleAssignment {
                return [pscustomobject]@{
                    Assignments     = @(
                        [pscustomobject]@{ principalId = 'p-1'; roleDefinitionId = 'role-ga'; AssignmentType = 'Eligible' },
                        [pscustomobject]@{ principalId = 'fa4efa4e-0000-4000-8000-000000000001'; roleDefinitionId = 'role-ga'; AssignmentType = 'Active' }
                    )
                    EligibleChecked = $true
                }
            }

            $result = Get-MtPrincipalPrivilegedRole -PrincipalId 'p-1'

            @($result.RolesByPrincipal['p-1']) | Should -Be @('Global Administrator (eligible)', 'Global Administrator via group Tier 0 Admins')
        }

        It 'does not return a group role for a principal that is not a member' {
            Mock -ModuleName Maester Get-MtDirectoryRoleAssignment {
                return [pscustomobject]@{
                    Assignments     = @([pscustomobject]@{ principalId = 'fa4efa4e-0000-4000-8000-000000000001'; roleDefinitionId = 'role-ga'; AssignmentType = 'Active' })
                    EligibleChecked = $true
                }
            }

            $result = Get-MtPrincipalPrivilegedRole -PrincipalId 'p-2'

            $result.RolesByPrincipal.Count | Should -Be 0
        }

        It 'does not return a role the group holds that is not privileged' {
            Mock -ModuleName Maester Get-MtDirectoryRoleAssignment {
                return [pscustomobject]@{
                    Assignments     = @([pscustomobject]@{ principalId = 'fa4efa4e-0000-4000-8000-000000000001'; roleDefinitionId = 'role-dr'; AssignmentType = 'Active' })
                    EligibleChecked = $true
                }
            }

            $result = Get-MtPrincipalPrivilegedRole -PrincipalId 'p-1'

            $result.RolesByPrincipal.Count | Should -Be 0
            Should -Invoke Get-MtGroupMember -ModuleName Maester -Times 0
        }

        It 'does not read members for a principal that is not a role-assignable group' {
            Mock -ModuleName Maester Get-MtDirectoryRoleAssignment {
                return [pscustomobject]@{
                    Assignments     = @([pscustomobject]@{ principalId = 'someone-else'; roleDefinitionId = 'role-ga'; AssignmentType = 'Active' })
                    EligibleChecked = $true
                }
            }

            $result = Get-MtPrincipalPrivilegedRole -PrincipalId 'p-1'

            $result.RolesByPrincipal.Count | Should -Be 0
            Should -Invoke Get-MtGroupMember -ModuleName Maester -Times 0
        }

        It 'does not read groups when only requested principals hold a privileged role' {
            Mock -ModuleName Maester Get-MtDirectoryRoleAssignment {
                return [pscustomobject]@{
                    Assignments     = @([pscustomobject]@{ principalId = 'p-1'; roleDefinitionId = 'role-ga'; AssignmentType = 'Active' })
                    EligibleChecked = $true
                }
            }

            $null = Get-MtPrincipalPrivilegedRole -PrincipalId 'p-1'

            Should -Invoke Invoke-MtGraphRequest -ModuleName Maester -Times 0 -ParameterFilter { $RelativeUri -eq 'groups' }
        }

        It 'keeps the direct roles and reports it when the group members cannot be read' {
            Mock -ModuleName Maester Get-MtDirectoryRoleAssignment {
                return [pscustomobject]@{
                    Assignments     = @(
                        [pscustomobject]@{ principalId = 'p-1'; roleDefinitionId = 'role-ga'; AssignmentType = 'Active' },
                        [pscustomobject]@{ principalId = 'fa4efa4e-0000-4000-8000-000000000001'; roleDefinitionId = 'role-ga'; AssignmentType = 'Active' }
                    )
                    EligibleChecked = $true
                }
            }
            Mock -ModuleName Maester Get-MtGroupMember { throw '403 Forbidden' } -ParameterFilter { $GroupId -eq 'fa4efa4e-0000-4000-8000-000000000001' }

            $result = Get-MtPrincipalPrivilegedRole -PrincipalId 'p-1'

            @($result.RolesByPrincipal['p-1']) | Should -Be @('Global Administrator')
            $result.GroupsChecked | Should -Be $false
        }

        It 'still reads the other groups when the members of one group cannot be read' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                return @(
                    [pscustomobject]@{ id = 'fa4efa4e-0000-4000-8000-000000000002'; displayName = 'Unreadable Admins' },
                    [pscustomobject]@{ id = 'fa4efa4e-0000-4000-8000-000000000001'; displayName = 'Tier 0 Admins' }
                )
            } -ParameterFilter { $RelativeUri -eq 'groups' -and $Filter -eq 'isAssignableToRole eq true' }
            Mock -ModuleName Maester Get-MtGroupMember { throw '403 Forbidden' } -ParameterFilter { $GroupId -eq 'fa4efa4e-0000-4000-8000-000000000002' }
            Mock -ModuleName Maester Get-MtDirectoryRoleAssignment {
                return [pscustomobject]@{
                    Assignments     = @(
                        [pscustomobject]@{ principalId = 'fa4efa4e-0000-4000-8000-000000000002'; roleDefinitionId = 'role-ga'; AssignmentType = 'Active' },
                        [pscustomobject]@{ principalId = 'fa4efa4e-0000-4000-8000-000000000001'; roleDefinitionId = 'role-ga'; AssignmentType = 'Active' }
                    )
                    EligibleChecked = $true
                }
            }

            $result = Get-MtPrincipalPrivilegedRole -PrincipalId 'p-1'

            @($result.RolesByPrincipal['p-1']) | Should -Be @('Global Administrator via group Tier 0 Admins')
            $result.GroupsChecked | Should -Be $false
        }
    }

    Context 'Service principals in a role-assignable group' {
        BeforeEach {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                return @([pscustomobject]@{ id = 'fa4efa4e-0000-4000-8000-000000000001'; displayName = 'Tier 0 Apps' })
            } -ParameterFilter { $RelativeUri -eq 'groups' -and $Filter -eq 'isAssignableToRole eq true' }
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                return @([pscustomobject]@{ '@odata.type' = '#microsoft.graph.group'; id = 'fa4efa4e-0000-4000-8000-000000000001' })
            } -ParameterFilter { $RelativeUri -eq 'servicePrincipals/sp-1/memberOf' }
            Mock -ModuleName Maester Invoke-MtGraphRequest { return @() } -ParameterFilter { $RelativeUri -eq 'servicePrincipals/sp-2/memberOf' }
            Mock -ModuleName Maester Get-MtDirectoryRoleAssignment {
                return [pscustomobject]@{
                    Assignments     = @([pscustomobject]@{ principalId = 'fa4efa4e-0000-4000-8000-000000000001'; roleDefinitionId = 'role-ga'; AssignmentType = 'Active' })
                    EligibleChecked = $true
                }
            }
        }

        It 'returns a privileged role held through a group the service principal is a member of, without reading group members' {
            $result = Get-MtPrincipalPrivilegedRole -PrincipalId 'sp-1', 'sp-2' -ServicePrincipal

            @($result.RolesByPrincipal['sp-1']) | Should -Be @('Global Administrator via group Tier 0 Apps')
            @($result.RolesByPrincipal.Keys) | Should -Be @('sp-1')
            $result.GroupsChecked | Should -BeTrue
            Should -Invoke Get-MtGroupMember -ModuleName Maester -Times 0
            Should -Invoke Invoke-MtGraphRequest -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $RelativeUri -eq 'servicePrincipals/sp-1/memberOf' -and $ApiVersion -eq 'v1.0' }
        }

        It 'does not return a group role to a service principal that is not a member, and reads no group members' {
            $result = Get-MtPrincipalPrivilegedRole -PrincipalId 'sp-2' -ServicePrincipal

            $result.RolesByPrincipal.Count | Should -Be 0
            $result.GroupsChecked | Should -BeTrue
            Should -Invoke Get-MtGroupMember -ModuleName Maester -Times 0
        }

        It 'reads group members, not group memberships, without -ServicePrincipal' {
            $null = Get-MtPrincipalPrivilegedRole -PrincipalId 'sp-1'

            Should -Invoke Get-MtGroupMember -ModuleName Maester -Times 1 -Exactly
            Should -Invoke Invoke-MtGraphRequest -ModuleName Maester -Times 0 -ParameterFilter { $RelativeUri -like 'servicePrincipals/*' }
        }

        It 'does not read group memberships when no role-assignable group holds a privileged role' {
            Mock -ModuleName Maester Get-MtDirectoryRoleAssignment {
                return [pscustomobject]@{
                    Assignments     = @([pscustomobject]@{ principalId = 'not-requested'; roleDefinitionId = 'role-ga'; AssignmentType = 'Active' })
                    EligibleChecked = $true
                }
            }

            $result = Get-MtPrincipalPrivilegedRole -PrincipalId 'sp-1' -ServicePrincipal

            $result.RolesByPrincipal.Count | Should -Be 0
            Should -Invoke Invoke-MtGraphRequest -ModuleName Maester -Times 0 -ParameterFilter { $RelativeUri -like 'servicePrincipals/*' }
        }

        It 'skips a service principal that is not found and reads the others' {
            # A single Invoke-MtGraphRequest call throws on a 404. sp-0 is read first.
            Mock -ModuleName Maester Invoke-MtGraphRequest { throw 'Response status code does not indicate success: NotFound (Not Found).' } -ParameterFilter { $RelativeUri -eq 'servicePrincipals/sp-0/memberOf' }

            $result = Get-MtPrincipalPrivilegedRole -PrincipalId 'sp-1', 'sp-0' -ServicePrincipal

            @($result.RolesByPrincipal['sp-1']) | Should -Be @('Global Administrator via group Tier 0 Apps')
            @($result.RolesByPrincipal.Keys) | Should -Be @('sp-1')
            $result.GroupsChecked | Should -BeTrue
        }

        It 'keeps the direct roles and reports it when the group memberships cannot be read' {
            Mock -ModuleName Maester Get-MtDirectoryRoleAssignment {
                return [pscustomobject]@{
                    Assignments     = @(
                        [pscustomobject]@{ principalId = 'sp-1'; roleDefinitionId = 'role-ga'; AssignmentType = 'Active' },
                        [pscustomobject]@{ principalId = 'fa4efa4e-0000-4000-8000-000000000001'; roleDefinitionId = 'role-ga'; AssignmentType = 'Active' }
                    )
                    EligibleChecked = $true
                }
            }
            Mock -ModuleName Maester Invoke-MtGraphRequest { throw '403 Forbidden' } -ParameterFilter { $RelativeUri -eq 'servicePrincipals/sp-1/memberOf' }

            $result = Get-MtPrincipalPrivilegedRole -PrincipalId 'sp-1' -ServicePrincipal

            @($result.RolesByPrincipal['sp-1']) | Should -Be @('Global Administrator')
            $result.GroupsChecked | Should -Be $false
        }

        It 'still reads the other service principals when one cannot be read' {
            # sp-0 is read first, so a failure there must not stop sp-1 from being read.
            Mock -ModuleName Maester Invoke-MtGraphRequest { throw '403 Forbidden' } -ParameterFilter { $RelativeUri -eq 'servicePrincipals/sp-0/memberOf' }

            $result = Get-MtPrincipalPrivilegedRole -PrincipalId 'sp-1', 'sp-0' -ServicePrincipal

            @($result.RolesByPrincipal['sp-1']) | Should -Be @('Global Administrator via group Tier 0 Apps')
            $result.GroupsChecked | Should -Be $false
        }
    }
}
