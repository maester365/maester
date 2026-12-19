Describe 'Test-MtAdUserDelegationDetails' -Tag 'Unit' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name Test-MtAdUserDelegationDetails

        function New-TestUser {
            param([string] $Name, [bool] $Unconstrained = $false, [bool] $ProtocolTransition = $false)
            [pscustomobject]@{
                SamAccountName             = $Name
                Name                       = $Name
                Enabled                    = $true
                TrustedForDelegation       = $Unconstrained
                TrustedToAuthForDelegation = $ProtocolTransition
                ServicePrincipalName       = [string[]]@()
                DistinguishedName          = "CN=$Name,CN=Users,DC=contoso,DC=com"
            }
        }

        Mock -ModuleName Maester Get-MtADDomainState { $script:DomainState }
        Mock -ModuleName Maester Add-MtTestResultDetail {}
    }

    It 'skips when the user inventory was not collected' {
        $script:DomainState = @{ Users = $null }

        Test-MtAdUserDelegationDetails | Should -BeNullOrEmpty

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -eq 'User data is unavailable.'
        }
    }

    It 'passes when no user has a delegation setting' {
        $script:DomainState = @{ Users = @(New-TestUser -Name 'alice') }

        Test-MtAdUserDelegationDetails | Should -BeTrue

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            -not $SkippedBecause
        }
    }

    It 'fails when a user is trusted for unconstrained delegation' {
        $script:DomainState = @{
            Users = @(
                New-TestUser -Name 'alice'
                New-TestUser -Name 'svc-unconstrained' -Unconstrained $true
            )
        }

        Test-MtAdUserDelegationDetails | Should -BeFalse

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Result -like '*| Unconstrained Delegation | 1 |*' -and
            $Result -like '*| svc-unconstrained | svc-unconstrained | True | Unconstrained | False |*'
        }
    }

    It 'passes when a user has protocol transition only' {
        $script:DomainState = @{ Users = @(New-TestUser -Name 'svc-transition' -ProtocolTransition $true) }

        Test-MtAdUserDelegationDetails | Should -BeTrue

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Result -like '*| Unconstrained Delegation | 0 |*' -and
            $Result -like '*| Protocol Transition Enabled | 1 |*' -and
            $Result -like '*| svc-transition | svc-transition | True | Constrained/Protocol Transition | False |*'
        }
    }
}
