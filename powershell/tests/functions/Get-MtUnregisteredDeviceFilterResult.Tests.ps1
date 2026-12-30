Describe 'Get-MtUnregisteredDeviceFilterResult' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force -WarningAction SilentlyContinue
    }

    It 'evaluates <Rule> as <Expected> for an unregistered device' -ForEach @(
        @{ Rule = 'device.extensionAttribute2 -ne "TeamsPhoneDevice"'; Expected = $true }
        @{ Rule = 'device.extensionAttribute2 -eq "TeamsPhoneDevice"'; Expected = $false }
        @{ Rule = 'device.extensionAttribute2 -eq null'; Expected = $true }
        @{ Rule = 'device.extensionAttribute2 -ne null'; Expected = $false }
        @{ Rule = 'device.extensionAttribute2 -eq "null"'; Expected = $false }
        @{ Rule = 'device.isCompliant -eq False'; Expected = $true }
        @{ Rule = 'device.isCompliant -ne True'; Expected = $true }
        @{ Rule = 'device.isCompliant -ne False'; Expected = $false }
        @{ Rule = 'device.isCompliant -eq null'; Expected = $false }
        @{ Rule = ' Device.IsCompliant -EQ "false" '; Expected = $true }
        @{ Rule = 'device.deviceOwnership -ne "Personal"'; Expected = $true }
        @{ Rule = 'device.trustType -ne "Workplace"'; Expected = $true }
        @{ Rule = 'device.operatingSystem -startsWith "Mac"'; Expected = $false }
        @{ Rule = 'device.displayName -notContains "LAB"'; Expected = $true }
        @{ Rule = 'device.systemLabels -notContains "MultiUser"'; Expected = $true }
        @{ Rule = 'device.mdmAppId -notIn ["0000000a-0000-0000-c000-000000000000"]'; Expected = $true }
        @{ Rule = 'device.model -in ["A", "B"]'; Expected = $false }
        @{ Rule = 'device.model -notEndsWith "A"'; Expected = $true }
        @{ Rule = 'device.displayName -eq "x -or device.model -ne y"'; Expected = $false }
        @{ Rule = 'device.displayName -eq "LAB (A)"'; Expected = $false }
        @{ Rule = 'device.operatingSystem -eq "Windows" -and device.isCompliant -ne True'; Expected = $false }
        @{ Rule = 'device.operatingSystem -eq "Windows" -or device.trustType -ne "AzureAD"'; Expected = $true }
        @{ Rule = 'device.isCompliant -eq False -or device.model -eq "A" -and device.model -eq "B"'; Expected = $true }
        @{ Rule = '(device.isCompliant -eq False -or device.model -eq "A") -and device.model -eq "B"'; Expected = $false }
        @{ Rule = 'device.model -eq "A" -and (device.model -ne "B" -or (device.trustType -eq null))'; Expected = $false }
    ) {
        $actual = InModuleScope Maester -Parameters @{ Rule = $Rule } {
            param($Rule)
            Get-MtUnregisteredDeviceFilterResult -Rule $Rule
        }
        $actual | Should -BeOfType [bool]
        $actual | Should -Be $Expected
    }

    It 'returns null for an unsupported or malformed rule [<Rule>]' -ForEach @(
        @{ Rule = '' }
        @{ Rule = '   ' }
        @{ Rule = '-not (device.trustType -eq "ServerAD")' }
        @{ Rule = 'device.model -matches "A"' }
        @{ Rule = 'device.unknown -eq null' }
        @{ Rule = '(device.model -eq "A"' }
        @{ Rule = 'device.model -eq "A")' }
        @{ Rule = 'device.displayName -eq "unfinished' }
        @{ Rule = 'device.model -in ["A",]' }
        @{ Rule = 'device.model -eq "A" -or' }
        @{ Rule = 'device.model -ne "A" -or device.model -matches "B"' }
        @{ Rule = 'device.model -eq "A" -and device.model -matches "B"' }
    ) {
        $actual = InModuleScope Maester -Parameters @{ Rule = $Rule } {
            param($Rule)
            Get-MtUnregisteredDeviceFilterResult -Rule $Rule
        }
        ($null -eq $actual) | Should -BeTrue
    }
}
