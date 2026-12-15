Describe 'Test-MtCaAllAppsExists' {
    BeforeAll {
        Import-Module "$PSScriptRoot\..\..\Maester.psd1" -Force
        . "$PSScriptRoot\..\helpers\Use-MtModuleFunction.ps1"
        # Check functions that became native tests are not exported.
        Use-MtModuleFunction -Name Test-MtCaAllAppsExists

        # An enabled policy that targets all users and all resources.
        function Get-TestCaPolicy {
            param([string] $DisplayName, [string[]] $BuiltInControls)
            [pscustomobject]@{
                id            = 'policy-1'
                displayName   = $DisplayName
                state         = 'enabled'
                conditions    = [pscustomobject]@{
                    users        = [pscustomobject]@{ includeUsers = @('All') }
                    applications = [pscustomobject]@{ includeApplications = @('All') }
                }
                grantControls = [pscustomobject]@{ operator = 'OR'; builtInControls = $BuiltInControls }
            }
        }
    }

    BeforeEach {
        Mock Add-MtTestResultDetail -ModuleName Maester { }
    }

    It 'Passes for a policy that targets all resources (SkipCheckAllUsers: <SkipCheckAllUsers>)' -ForEach @(
        @{ SkipCheckAllUsers = $false }
        @{ SkipCheckAllUsers = $true }
    ) {
        $policies = @(Get-TestCaPolicy -DisplayName 'Require MFA' -BuiltInControls 'mfa')
        Mock Get-MtConditionalAccessPolicy -ModuleName Maester { $policies }

        Test-MtCaAllAppsExists -SkipCheckAllUsers:$SkipCheckAllUsers | Should -BeTrue
    }

    It 'Does not count a policy that requires <Controls> (SkipCheckAllUsers: <SkipCheckAllUsers>)' -ForEach @(
        @{ Controls = @('mfa', 'passwordChange'); SkipCheckAllUsers = $false }
        @{ Controls = @('mfa', 'passwordChange'); SkipCheckAllUsers = $true }
        @{ Controls = @('riskRemediation'); SkipCheckAllUsers = $false }
        @{ Controls = @('riskRemediation'); SkipCheckAllUsers = $true }
    ) {
        # Both controls need a user risk condition, so they act only on risky users.
        $policies = @(Get-TestCaPolicy -DisplayName 'Remediate user risk' -BuiltInControls $Controls)
        Mock Get-MtConditionalAccessPolicy -ModuleName Maester { $policies }

        Test-MtCaAllAppsExists -SkipCheckAllUsers:$SkipCheckAllUsers | Should -BeFalse
    }
}
