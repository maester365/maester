Describe 'Test-MtCisWorkloadIdentityPrivilegedRole (CIS M365 v8.0.0 5.1.5.7)' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force -WarningAction SilentlyContinue
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name Test-MtCisWorkloadIdentityPrivilegedRole
        $script:globalAdmin = '62e90394-69f5-4237-9190-012177145e10'

        function New-Assignment {
            param([string] $PrincipalId, [string] $Type, [string] $End, [switch] $NoEndProperty)
            $a = [ordered]@{ roleDefinitionId = $script:globalAdmin; principalId = $PrincipalId; principal = [pscustomobject]@{ '@odata.type' = $Type; displayName = "name-$PrincipalId" } }
            if (-not $NoEndProperty) { $a.endDateTime = $End }
            [pscustomobject]$a
        }
    }

    BeforeEach {
        $script:assignments = @()
        $script:members = @()
        Mock -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter { $RelativeUri -eq 'roleManagement/directory/roleDefinitions' } {
            @([pscustomobject]@{ id = $script:globalAdmin; templateId = $script:globalAdmin; displayName = 'Global Administrator'; isPrivileged = $true })
        }
        Mock -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter { $RelativeUri -like 'groups/*' } { $script:members }
        Mock -ModuleName Maester Get-MtDirectoryRoleAssignment { [pscustomobject]@{ Assignments = $script:assignments; EligibleChecked = $false } }
        Mock -ModuleName Maester Add-MtTestResultDetail { }
    }

    It 'passes when only users hold privileged roles' {
        $script:assignments = @(New-Assignment -PrincipalId 'u1' -Type '#microsoft.graph.user')
        Test-MtCisWorkloadIdentityPrivilegedRole | Should -BeTrue
    }

    It 'fails a permanent assignment to a service principal (PIM schedule without end)' {
        $script:assignments = @(New-Assignment -PrincipalId 'sp1' -Type '#microsoft.graph.servicePrincipal')
        Test-MtCisWorkloadIdentityPrivilegedRole | Should -BeFalse
    }

    It 'fails an assignment to a service principal without P2 (roleAssignments have no end)' {
        $script:assignments = @(New-Assignment -PrincipalId 'sp1' -Type '#microsoft.graph.servicePrincipal' -NoEndProperty)
        Test-MtCisWorkloadIdentityPrivilegedRole | Should -BeFalse
    }

    It 'passes a time-bound assignment to a service principal' {
        $script:assignments = @(New-Assignment -PrincipalId 'sp1' -Type '#microsoft.graph.servicePrincipal' -End '2027-01-01T00:00:00Z')
        Test-MtCisWorkloadIdentityPrivilegedRole | Should -BeTrue
    }

    It 'fails a permanent assignment to an agent identity' {
        $script:assignments = @(New-Assignment -PrincipalId 'ai1' -Type '#microsoft.graph.agentIdentity')
        Test-MtCisWorkloadIdentityPrivilegedRole | Should -BeFalse
    }

    It 'fails a role-assigned group that has a service principal as member' {
        $script:assignments = @(New-Assignment -PrincipalId 'g1' -Type '#microsoft.graph.group')
        $script:members = @([pscustomobject]@{ '@odata.type' = '#microsoft.graph.servicePrincipal'; id = 'sp2'; displayName = 'Automation' })
        Test-MtCisWorkloadIdentityPrivilegedRole | Should -BeFalse
    }

    It 'passes a role-assigned group with only users' {
        $script:assignments = @(New-Assignment -PrincipalId 'g1' -Type '#microsoft.graph.group')
        $script:members = @([pscustomobject]@{ '@odata.type' = '#microsoft.graph.user'; id = 'u2' })
        Test-MtCisWorkloadIdentityPrivilegedRole | Should -BeTrue
    }

    It 'asks for investigation when group members cannot be read' {
        $script:assignments = @(New-Assignment -PrincipalId 'g1' -Type '#microsoft.graph.group')
        Mock -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter { $RelativeUri -like 'groups/*' } { throw 'Forbidden' }
        Test-MtCisWorkloadIdentityPrivilegedRole | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Investigate }
    }

    It 'tells service principals with the same name apart by object ID, application ID and scope' {
        $script:assignments = @(
            [pscustomobject]@{ roleDefinitionId = $script:globalAdmin; principalId = 'sp-a'; directoryScopeId = '/'; principal = [pscustomobject]@{ '@odata.type' = '#microsoft.graph.servicePrincipal'; displayName = 'Integration'; appId = 'app-a' } }
            [pscustomobject]@{ roleDefinitionId = $script:globalAdmin; principalId = 'sp-b'; directoryScopeId = '/administrativeUnits/au-1'; principal = [pscustomobject]@{ '@odata.type' = '#microsoft.graph.servicePrincipal'; displayName = 'Integration'; appId = 'app-b' } }
        )
        Test-MtCisWorkloadIdentityPrivilegedRole | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Result -like '*| Integration | servicePrincipal | sp-a | app-a | Global Administrator | Tenant | Permanent assignment |*' -and
            $Result -like '*| Integration | servicePrincipal | sp-b | app-b | Global Administrator | /administrativeUnits/au-1 | Permanent assignment |*'
        }
    }

    It 'shows the object and application ID of a service principal in a role-assigned group' {
        $script:assignments = @(New-Assignment -PrincipalId 'g1' -Type '#microsoft.graph.group')
        $script:members = @([pscustomobject]@{ '@odata.type' = '#microsoft.graph.servicePrincipal'; id = 'sp2'; displayName = 'Automation'; appId = 'app-2' })
        Test-MtCisWorkloadIdentityPrivilegedRole | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Result -like '*| Automation | servicePrincipal | sp2 | app-2 | Global Administrator | Tenant | Member of role-assigned group name-g1 |*' }
    }
}
