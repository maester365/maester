Describe 'Test-MtEntraHardDeleteProtectedAction' {
    BeforeAll {
        Import-Module $PSScriptRoot/../../Maester.psd1 -Force
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        # Check functions that became native tests are not exported.
        Use-MtModuleFunction -Name Test-MtEntraHardDeleteProtectedAction
    }

    BeforeEach {
        $State = @{ Detail = $null; ContextId = $null; Policies = @() }

        Mock -ModuleName Maester Add-MtTestResultDetail -MockWith {
            param($Result)
            $State.Detail = $Result
        }.GetNewClosure()
        Mock -ModuleName Maester Invoke-MtGraphRequest -MockWith {
            [pscustomobject]@{
                id                              = 'microsoft.directory-deletedItems-delete-delete'
                name                            = 'microsoft.directory/deletedItems/delete'
                authenticationContextId         = $State.ContextId
                isAuthenticationContextSettable = $true
            }
        }.GetNewClosure()
        Mock -ModuleName Maester Get-MtConditionalAccessPolicy -MockWith { $State.Policies }.GetNewClosure()

        function Get-Policy {
            param($Name, $State, $ContextIds, $IncludeUsers = @('All'), $IncludeRoles = @(), $ExcludeRoles = @())
            [pscustomobject]@{
                displayName = $Name
                state       = $State
                conditions  = [pscustomobject]@{
                    applications = [pscustomobject]@{ includeAuthenticationContextClassReferences = @($ContextIds) }
                    users        = [pscustomobject]@{ includeUsers = @($IncludeUsers); includeRoles = @($IncludeRoles); excludeRoles = @($ExcludeRoles) }
                }
            }
        }
    }

    It 'reads the deletedItems delete resource action from beta' {
        $null = Test-MtEntraHardDeleteProtectedAction
        Should -Invoke -ModuleName Maester Invoke-MtGraphRequest -Times 1 -Exactly -ParameterFilter {
            $ApiVersion -eq 'beta' -and
            $RelativeUri -eq 'roleManagement/directory/resourceNamespaces/microsoft.directory/resourceActions/microsoft.directory-deletedItems-delete-delete'
        }
    }

    It 'fails when the permission has no authentication context' {
        Test-MtEntraHardDeleteProtectedAction | Should -BeFalse
        $State.Detail | Should -Match 'is not a protected action'
    }

    It 'fails when only a report-only policy targets the authentication context' {
        $State.ContextId = 'c1'
        $State.Policies = @(
            Get-Policy -Name 'Step up for deletes' -State 'enabledForReportingButNotEnforced' -ContextIds 'c1'
            Get-Policy -Name 'Other context' -State 'enabled' -ContextIds 'c2'
        )

        Test-MtEntraHardDeleteProtectedAction | Should -BeFalse
        $State.Detail | Should -Match 'no enabled Conditional Access policy that targets it'
        $State.Detail | Should -Match '\| Step up for deletes \| enabledForReportingButNotEnforced \| All users \|'
        $State.Detail | Should -Not -Match 'Other context'
    }

    It 'passes when an enabled policy targets the authentication context' {
        $State.ContextId = 'c1'
        $State.Policies = @(Get-Policy -Name 'Step up \| for deletes' -State 'enabled' -ContextIds @('c3', 'c1'))

        Test-MtEntraHardDeleteProtectedAction | Should -BeTrue
        $State.Detail | Should -Match 'Well done'
        $State.Detail | Should -Match '\| enabled \| All users \|'
    }

    It 'passes when an enabled policy applies to the Global Administrator role' {
        $State.ContextId = 'c1'
        $State.Policies = @(Get-Policy -Name 'Admins step up' -State 'enabled' -ContextIds 'c1' -IncludeUsers @() -IncludeRoles @('62e90394-69f5-4237-9190-012177145e10'))

        Test-MtEntraHardDeleteProtectedAction | Should -BeTrue
        $State.Detail | Should -Match '\| Global Administrator role \|'
    }

    It 'fails when the only enabled policy applies to selected users' {
        $State.ContextId = 'c1'
        $State.Policies = @(Get-Policy -Name 'Pilot' -State 'enabled' -ContextIds 'c1' -IncludeUsers @('aaaaaaaa-1111-1111-1111-111111111111'))

        Test-MtEntraHardDeleteProtectedAction | Should -BeFalse
        $State.Detail | Should -Match '\| Pilot \| enabled \| Selected users, groups or roles \|'
    }

    It 'fails when the only enabled policy includes all users but excludes the Global Administrator role' {
        $State.ContextId = 'c1'
        $State.Policies = @(Get-Policy -Name 'All but GA' -State 'enabled' -ContextIds 'c1' -IncludeUsers @('All') -IncludeRoles @() -ExcludeRoles @('62e90394-69f5-4237-9190-012177145e10'))

        Test-MtEntraHardDeleteProtectedAction | Should -BeFalse
        $State.Detail | Should -Match '\| All but GA \| enabled \| Excludes the Global Administrator role \|'
    }
}
