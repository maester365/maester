Describe 'Get-MtCisAssignedAdministratorScope' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force -WarningAction SilentlyContinue
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name Get-MtCisAssignedAdministratorScope

        $script:globalAdmin = '62e90394-69f5-4237-9190-012177145e10'
        $script:userAdmin = 'fe930be7-5e62-47db-91af-98c3a49a38b1'
        $script:dirSync = 'd29b2b05-8046-44ba-8758-1e26182fcf32'
        $script:customRole = 'aaaaaaaa-0000-0000-0000-000000000001'

        function New-Assignment {
            param([string] $RoleId, [string] $PrincipalId, [string] $Type = '#microsoft.graph.user', [string] $Scope = '/')
            [PSCustomObject]@{
                roleDefinitionId = $RoleId
                principalId      = $PrincipalId
                directoryScopeId = $Scope
                principal        = [PSCustomObject]@{ '@odata.type' = $Type; id = $PrincipalId; displayName = "name-$PrincipalId" }
                AssignmentType   = 'Active'
            }
        }
    }

    BeforeEach {
        Mock -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter { $RelativeUri -eq 'roleManagement/directory/roleDefinitions' } {
            @(
                [PSCustomObject]@{ id = $script:globalAdmin; templateId = $script:globalAdmin; displayName = 'Global Administrator'; isBuiltIn = $true }
                [PSCustomObject]@{ id = $script:userAdmin; templateId = $script:userAdmin; displayName = 'User Administrator'; isBuiltIn = $true }
                [PSCustomObject]@{ id = $script:dirSync; templateId = $script:dirSync; displayName = 'Directory Synchronization Accounts'; isBuiltIn = $true }
                [PSCustomObject]@{ id = $script:customRole; templateId = $script:customRole; displayName = 'Custom helpdesk'; isBuiltIn = $false }
            )
        }
    }

    It 'returns a built-in role with a tenant-wide assignment as a role to include' {
        Mock -ModuleName Maester Get-MtDirectoryRoleAssignment { [PSCustomObject]@{ Assignments = @(New-Assignment -RoleId $script:globalAdmin -PrincipalId 'u1'); EligibleChecked = $true } }

        $scope = Get-MtCisAssignedAdministratorScope
        $scope.RoleIds | Should -Be @($script:globalAdmin)
        $scope.RoleNames[$script:globalAdmin] | Should -Be 'Global Administrator'
        $scope.Principals | Should -HaveCount 0
        $scope.EligibleChecked | Should -BeTrue
    }

    It 'returns the holders of a custom role and of a scoped built-in role as principals' {
        Mock -ModuleName Maester Get-MtDirectoryRoleAssignment {
            [PSCustomObject]@{ Assignments = @(
                    New-Assignment -RoleId $script:customRole -PrincipalId 'u2'
                    New-Assignment -RoleId $script:userAdmin -PrincipalId 'g1' -Type '#microsoft.graph.group' -Scope '/administrativeUnits/au1'
                ); EligibleChecked = $false }
        }

        $scope = Get-MtCisAssignedAdministratorScope
        $scope.RoleIds | Should -HaveCount 0
        @($scope.Principals.Id) | Should -Be @('u2', 'g1')
        @($scope.Principals.Role) | Should -Be @('Custom helpdesk', 'User Administrator')
        $scope.EligibleChecked | Should -BeFalse
    }

    It 'ignores service principals, agent identities and the directory synchronization role' {
        Mock -ModuleName Maester Get-MtDirectoryRoleAssignment {
            [PSCustomObject]@{ Assignments = @(
                    New-Assignment -RoleId $script:globalAdmin -PrincipalId 'sp1' -Type '#microsoft.graph.servicePrincipal'
                    New-Assignment -RoleId $script:customRole -PrincipalId 'ai1' -Type '#microsoft.graph.agentIdentity'
                    New-Assignment -RoleId $script:dirSync -PrincipalId 'u3'
                ); EligibleChecked = $true }
        }

        $scope = Get-MtCisAssignedAdministratorScope
        $scope.RoleIds | Should -HaveCount 0
        $scope.Principals | Should -HaveCount 0
    }
}
