BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
}

Describe 'MT.1008 MFA for Azure management' {
    BeforeEach {
        InModuleScope Maester {
            $script:mfaPolicy = @{
                id = 'policy-mfa'; displayName = 'MFA for Azure management'; state = 'enabled'
                grantControls = @{ builtInControls = @('mfa') }
                conditions = @{
                    users        = @{ includeUsers = @('All') }
                    applications = @{ includeApplications = @('797f4846-ba00-4fd7-ba43-dac1f8f63013') }
                }
            }
            $script:policies = @($script:mfaPolicy)
            Mock Get-MtConditionalAccessPolicy { $script:policies }
            Mock Add-MtTestResultDetail { }
        }
    }

    It 'Passes when an enabled policy requires MFA for all users on Azure management' {
        InModuleScope Maester {
            Test-MtCaMfaForAdminManagement | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter {
                $GraphObjectType -eq 'ConditionalAccess' -and $GraphObjects.Count -eq 1
            }
        }
    }

    It 'Fails when the only MFA policy applies in response to user risk' {
        InModuleScope Maester {
            $script:mfaPolicy.conditions.userRiskLevels = @('high')
            Test-MtCaMfaForAdminManagement | Should -BeFalse
        }
    }

    It 'Reports the error that stopped the check' {
        InModuleScope Maester {
            Mock Get-MtConditionalAccessPolicy { throw 'Conditional Access policies could not be read' }

            # The error path once called Add-MtTestResultDetail with a parameter it does not have, so the check
            # ended with a parameter error in place of the error from Graph.
            Test-MtCaMfaForAdminManagement | Should -BeFalse

            Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter {
                $SkippedBecause -eq 'Error' -and $SkippedError.Exception.Message -eq 'Conditional Access policies could not be read'
            }
        }
    }
}
