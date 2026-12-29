Describe 'Test-MtAdPasswordComplexityRequired' -Tag 'Unit' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name Test-MtAdPasswordComplexityRequired

        Mock -ModuleName Maester Get-MtADDomainState { $script:DomainState }
        Mock -ModuleName Maester Add-MtTestResultDetail {}
    }

    It 'passes when complexity is enabled' {
        $script:DomainState = @{ Domain = [pscustomobject]@{ PwdProperties = 1 } }

        Test-MtAdPasswordComplexityRequired | Should -BeTrue

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            -not $Investigate -and $Result -like '*| Password Complexity | Enabled |*'
        }
    }

    It 'asks for a review instead of failing when complexity is disabled' {
        $script:DomainState = @{ Domain = [pscustomobject]@{ PwdProperties = 0 } }

        Test-MtAdPasswordComplexityRequired | Should -BeNullOrEmpty

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Investigate -and $Result -like '*| Password Complexity | Disabled |*' -and $Result -like '*AD-PWDPOL-03*'
        }
    }

    It 'fails when complexity is disabled and RequireComplexity is set' {
        $script:DomainState = @{ Domain = [pscustomobject]@{ PwdProperties = 16 } }

        Test-MtAdPasswordComplexityRequired -RequireComplexity | Should -BeFalse

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            -not $Investigate -and $Result -like '*RequireComplexity) | Yes |*'
        }
    }

    It 'reads only the complexity bit of pwdProperties' {
        $script:DomainState = @{ Domain = [pscustomobject]@{ PwdProperties = 17 } }

        Test-MtAdPasswordComplexityRequired -RequireComplexity | Should -BeTrue
    }
}
