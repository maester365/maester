Describe 'Test-MtCisaManagedDeviceRegistration' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name Test-MtCisaManagedDeviceRegistration

        function Get-TestManagedDeviceRegistrationPolicy {
            param(
                [string] $DisplayName = 'Managed device registration policy',
                [string] $State = 'enabled',
                [string[]] $IncludeUsers = @('All'),
                [string[]] $IncludeUserActions = @('urn:user:registersecurityinfo'),
                [string[]] $BuiltInControls = @(),
                [string] $Operator = 'OR'
            )

            [pscustomobject]@{
                id = 'managed-device-registration-policy'
                displayName = $DisplayName
                state = $State
                conditions = [pscustomobject]@{
                    users = [pscustomobject]@{
                        includeUsers = $IncludeUsers
                    }
                    applications = [pscustomobject]@{
                        includeUserActions = $IncludeUserActions
                    }
                }
                grantControls = [pscustomobject]@{
                    builtInControls = $BuiltInControls
                    operator = $Operator
                }
            }
        }
    }

    BeforeEach {
        $script:managedDeviceRegistrationPolicies = @()
        $script:testResultMarkdown = $null

        Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
            $script:managedDeviceRegistrationPolicies
        }
        Mock -ModuleName Maester Add-MtTestResultDetail {
            param($Result)

            $script:testResultMarkdown = $Result
        }
    }

    It 'passes for <Name> with operator <Operator>' -ForEach @(
        @{ Name = 'compliant device only'; Controls = @('compliantDevice'); Operator = 'OR' }
        @{ Name = 'compliant device only'; Controls = @('compliantDevice'); Operator = 'AND' }
        @{ Name = 'hybrid joined device only'; Controls = @('domainJoinedDevice'); Operator = 'OR' }
        @{ Name = 'hybrid joined device only'; Controls = @('domainJoinedDevice'); Operator = 'AND' }
        @{ Name = 'both device controls'; Controls = @('compliantDevice', 'domainJoinedDevice'); Operator = 'OR' }
        @{ Name = 'both device controls'; Controls = @('compliantDevice', 'domainJoinedDevice'); Operator = 'AND' }
        @{ Name = 'a managed-device control plus another control'; Controls = @('compliantDevice', 'mfa'); Operator = 'OR' }
    ) {
        $script:managedDeviceRegistrationPolicies = @(
            Get-TestManagedDeviceRegistrationPolicy -BuiltInControls $Controls -Operator $Operator
        )

        Test-MtCisaManagedDeviceRegistration | Should -BeTrue
        $script:testResultMarkdown | Should -Match '^Well done\.'
        $script:testResultMarkdown | Should -Match 'grant control'
    }

    It 'keeps SkipHybridJoinCheck compatible when only the hybrid joined control exists' {
        $script:managedDeviceRegistrationPolicies = @(
            Get-TestManagedDeviceRegistrationPolicy -BuiltInControls 'domainJoinedDevice'
        )

        Test-MtCisaManagedDeviceRegistration -SkipHybridJoinCheck | Should -BeTrue
    }

    It 'fails when no managed-device control exists' {
        $script:managedDeviceRegistrationPolicies = @(
            Get-TestManagedDeviceRegistrationPolicy -BuiltInControls 'mfa'
        )

        Test-MtCisaManagedDeviceRegistration | Should -BeFalse
        $script:testResultMarkdown | Should -Match 'No enabled Conditional Access policy targeting all users for security information registration'
    }

    It 'fails when the matching policy is disabled' {
        $script:managedDeviceRegistrationPolicies = @(
            Get-TestManagedDeviceRegistrationPolicy -State 'disabled' -BuiltInControls 'compliantDevice'
        )

        Test-MtCisaManagedDeviceRegistration | Should -BeFalse
    }

    It 'fails when the matching policy does not target security information registration' {
        $script:managedDeviceRegistrationPolicies = @(
            Get-TestManagedDeviceRegistrationPolicy -IncludeUserActions 'urn:user:registerdevice' -BuiltInControls 'compliantDevice'
        )

        Test-MtCisaManagedDeviceRegistration | Should -BeFalse
    }

    It 'fails when the matching policy does not include all users' {
        $script:managedDeviceRegistrationPolicies = @(
            Get-TestManagedDeviceRegistrationPolicy -IncludeUsers 'user-id' -BuiltInControls 'compliantDevice'
        )

        Test-MtCisaManagedDeviceRegistration | Should -BeFalse
    }
}
