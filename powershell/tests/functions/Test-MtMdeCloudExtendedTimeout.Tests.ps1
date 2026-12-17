Describe 'Test-MtMdeCloudExtendedTimeout' -Tag 'Unit' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name Test-MtMdeCloudExtendedTimeout

        Mock -ModuleName Maester Get-MdeDeviceCount { 1 }
        Mock -ModuleName Maester Get-MdePolicyConfiguration { @{ TotalCount = 1 } }
        Mock -ModuleName Maester Test-MdePolicyCompliance { @{ IsCompliant = $true } }
        Mock -ModuleName Maester Get-MdeComplianceResultMarkdown { 'result' }
        Mock -ModuleName Maester Add-MtTestResultDetail {}
    }

    It 'checks the default range of 30 to 50 seconds' {
        Test-MtMdeCloudExtendedTimeout | Should -BeTrue

        Should -Invoke Test-MdePolicyCompliance -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $SettingId -eq 'device_vendor_msft_policy_config_defender_cloudextendedtimeout' -and $ComplianceCheck -eq 'Range' -and $RangeMin -eq 30 -and $RangeMax -eq 50
        }
        Should -Invoke Get-MdeComplianceResultMarkdown -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $ExpectedState -eq 'correctly configured between 30-50 seconds'
        }
    }

    It 'checks the range set by the parameters' {
        Test-MtMdeCloudExtendedTimeout -MinimumCloudExtendedTimeoutSeconds 20 -MaximumCloudExtendedTimeoutSeconds 40 | Should -BeTrue

        Should -Invoke Test-MdePolicyCompliance -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $RangeMin -eq 20 -and $RangeMax -eq 40
        }
        Should -Invoke Get-MdeComplianceResultMarkdown -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $ExpectedState -eq 'correctly configured between 20-40 seconds'
        }
    }

    It 'returns the compliance result' {
        Mock -ModuleName Maester Test-MdePolicyCompliance { @{ IsCompliant = $false } }

        Test-MtMdeCloudExtendedTimeout -MinimumCloudExtendedTimeoutSeconds 20 | Should -BeFalse
    }

    It 'is skipped without reading policies when the minimum is greater than the maximum' {
        Test-MtMdeCloudExtendedTimeout -MinimumCloudExtendedTimeoutSeconds 45 -MaximumCloudExtendedTimeoutSeconds 35 | Should -BeNullOrEmpty

        Should -Invoke Get-MdePolicyConfiguration -ModuleName Maester -Times 0 -Exactly
        Should -Invoke Test-MdePolicyCompliance -ModuleName Maester -Times 0 -Exactly
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -like '*greater than*'
        }
    }

    It 'rejects <Name> = <Value>, outside 1 to 50 seconds' -ForEach @(
        @{ Name = 'MinimumCloudExtendedTimeoutSeconds'; Value = 0 }
        @{ Name = 'MaximumCloudExtendedTimeoutSeconds'; Value = 51 }
    ) {
        $arguments = @{ $Name = $Value }
        { Test-MtMdeCloudExtendedTimeout @arguments } | Should -Throw
    }
}
