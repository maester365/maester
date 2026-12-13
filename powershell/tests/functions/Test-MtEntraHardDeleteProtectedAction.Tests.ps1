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
            param($Name, $State, $ContextIds)
            [pscustomobject]@{
                displayName = $Name
                state       = $State
                conditions  = [pscustomobject]@{
                    applications = [pscustomobject]@{ includeAuthenticationContextClassReferences = @($ContextIds) }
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
            Get-Policy 'Step up for deletes' 'enabledForReportingButNotEnforced' 'c1'
            Get-Policy 'Other context' 'enabled' 'c2'
        )

        Test-MtEntraHardDeleteProtectedAction | Should -BeFalse
        $State.Detail | Should -Match 'no enabled Conditional Access policy'
        $State.Detail | Should -Match '\| Step up for deletes \| enabledForReportingButNotEnforced \|'
        $State.Detail | Should -Not -Match 'Other context'
    }

    It 'passes when an enabled policy targets the authentication context' {
        $State.ContextId = 'c1'
        $State.Policies = @(Get-Policy 'Step up \| for deletes' 'enabled' @('c3', 'c1'))

        Test-MtEntraHardDeleteProtectedAction | Should -BeTrue
        $State.Detail | Should -Match 'Well done'
        $State.Detail | Should -Match '\| enabled \|'
    }
}
