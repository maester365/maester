Describe 'Test-MtCisaManagedDevice' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name Test-MtCisaManagedDevice

        function Get-TestManagedDevicePolicy {
            param(
                [string] $DisplayName = 'Managed device policy',
                [string] $State = 'enabled',
                [string[]] $IncludeUsers = @('All'),
                [string[]] $IncludeApplications = @('All'),
                [string[]] $BuiltInControls = @(),
                [string] $Operator = 'OR'
            )

            [pscustomobject]@{
                id = 'managed-device-policy'
                displayName = $DisplayName
                state = $State
                conditions = [pscustomobject]@{
                    users = [pscustomobject]@{
                        includeUsers = $IncludeUsers
                    }
                    applications = [pscustomobject]@{
                        includeApplications = $IncludeApplications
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
        $script:managedDevicePolicies = @()
        $script:testResultMarkdown = $null

        Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
            $script:managedDevicePolicies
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
        $script:managedDevicePolicies = @(
            Get-TestManagedDevicePolicy -BuiltInControls $Controls -Operator $Operator
        )

        Test-MtCisaManagedDevice | Should -BeTrue
        $script:testResultMarkdown | Should -Match '^Well done\.'
        $script:testResultMarkdown | Should -Match 'grant control'
    }

    It 'keeps SkipHybridJoinCheck compatible when only the hybrid joined control exists' {
        $script:managedDevicePolicies = @(
            Get-TestManagedDevicePolicy -BuiltInControls 'domainJoinedDevice'
        )

        Test-MtCisaManagedDevice -SkipHybridJoinCheck | Should -BeTrue
    }

    It 'fails when no managed-device control exists' {
        $script:managedDevicePolicies = @(
            Get-TestManagedDevicePolicy -BuiltInControls 'mfa'
        )

        Test-MtCisaManagedDevice | Should -BeFalse
        $script:testResultMarkdown | Should -Match 'No enabled Conditional Access policy targeting all users and all resources'
    }

    It 'fails when the matching policy is disabled' {
        $script:managedDevicePolicies = @(
            Get-TestManagedDevicePolicy -State 'disabled' -BuiltInControls 'compliantDevice'
        )

        Test-MtCisaManagedDevice | Should -BeFalse
    }

    It 'fails when the matching policy does not include all applications' {
        $script:managedDevicePolicies = @(
            Get-TestManagedDevicePolicy -IncludeApplications 'application-id' -BuiltInControls 'compliantDevice'
        )

        Test-MtCisaManagedDevice | Should -BeFalse
    }

    It 'fails when the matching policy does not include all users' {
        $script:managedDevicePolicies = @(
            Get-TestManagedDevicePolicy -IncludeUsers 'user-id' -BuiltInControls 'compliantDevice'
        )

        Test-MtCisaManagedDevice | Should -BeFalse
    }
}
