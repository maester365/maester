Describe 'Test-MtMdeCpuLoadFactor' -Tag 'Unit' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name Test-MtMdeCpuLoadFactor

        Mock -ModuleName Maester Get-MdeDeviceCount { 1 }
        Mock -ModuleName Maester Get-MdePolicyConfiguration { @{ TotalCount = 1 } }
        Mock -ModuleName Maester Test-MdePolicyCompliance { @{ IsCompliant = $true } }
        Mock -ModuleName Maester Get-MdeComplianceResultMarkdown { 'result' }
        Mock -ModuleName Maester Add-MtTestResultDetail {}
    }

    It 'checks the default range of 20 to 30 percent' {
        Test-MtMdeCpuLoadFactor | Should -BeTrue

        Should -Invoke Test-MdePolicyCompliance -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $SettingId -eq 'device_vendor_msft_policy_config_defender_avgcpuloadfactor' -and $ComplianceCheck -eq 'Range' -and $RangeMin -eq 20 -and $RangeMax -eq 30
        }
        Should -Invoke Get-MdeComplianceResultMarkdown -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $ExpectedState -eq 'correctly configured between 20-30%'
        }
    }

    It 'checks the range set by the parameters' {
        Test-MtMdeCpuLoadFactor -MinimumCpuLoadFactorPercent 10 -MaximumCpuLoadFactorPercent 50 | Should -BeTrue

        Should -Invoke Test-MdePolicyCompliance -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $RangeMin -eq 10 -and $RangeMax -eq 50
        }
        Should -Invoke Get-MdeComplianceResultMarkdown -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $ExpectedState -eq 'correctly configured between 10-50%'
        }
    }

    It 'returns the compliance result' {
        Mock -ModuleName Maester Test-MdePolicyCompliance { @{ IsCompliant = $false } }

        Test-MtMdeCpuLoadFactor -MaximumCpuLoadFactorPercent 50 | Should -BeFalse
    }

    It 'is skipped without reading policies when the minimum is greater than the maximum' {
        Test-MtMdeCpuLoadFactor -MinimumCpuLoadFactorPercent 40 -MaximumCpuLoadFactorPercent 30 | Should -BeNullOrEmpty

        Should -Invoke Get-MdePolicyConfiguration -ModuleName Maester -Times 0 -Exactly
        Should -Invoke Test-MdePolicyCompliance -ModuleName Maester -Times 0 -Exactly
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -like '*greater than*'
        }
    }

    It 'rejects <Name> = <Value>, outside 5 to 99 percent' -ForEach @(
        @{ Name = 'MinimumCpuLoadFactorPercent'; Value = 4 }
        @{ Name = 'MinimumCpuLoadFactorPercent'; Value = 0 }
        @{ Name = 'MaximumCpuLoadFactorPercent'; Value = 100 }
        @{ Name = 'MaximumCpuLoadFactorPercent'; Value = 101 }
    ) {
        $arguments = @{ $Name = $Value }
        { Test-MtMdeCpuLoadFactor @arguments } | Should -Throw
    }
}
