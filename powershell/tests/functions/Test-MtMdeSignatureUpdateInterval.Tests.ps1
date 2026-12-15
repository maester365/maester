Describe 'Test-MtMdeSignatureUpdateInterval' -Tag 'Unit' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name Test-MtMdeSignatureUpdateInterval

        Mock -ModuleName Maester Get-MdeDeviceCount { 1 }
        Mock -ModuleName Maester Get-MdePolicyConfiguration { @{ TotalCount = 1 } }
        Mock -ModuleName Maester Test-MdePolicyCompliance { @{ IsCompliant = $true } }
        Mock -ModuleName Maester Get-MdeComplianceResultMarkdown { 'result' }
        Mock -ModuleName Maester Add-MtTestResultDetail {}
    }

    It 'checks the default range of 1 to 4 hours' {
        Test-MtMdeSignatureUpdateInterval | Should -BeTrue

        Should -Invoke Test-MdePolicyCompliance -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $ComplianceCheck -eq 'Range' -and $RangeMin -eq 1 -and $RangeMax -eq 4
        }
        Should -Invoke Get-MdeComplianceResultMarkdown -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $ExpectedState -eq 'correctly configured between 1-4 hours'
        }
    }

    It 'checks the range set by the parameters' {
        Test-MtMdeSignatureUpdateInterval -MinimumSignatureUpdateIntervalHours 2 -MaximumSignatureUpdateIntervalHours 8 | Should -BeTrue

        Should -Invoke Test-MdePolicyCompliance -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $RangeMin -eq 2 -and $RangeMax -eq 8
        }
        Should -Invoke Get-MdeComplianceResultMarkdown -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $ExpectedState -eq 'correctly configured between 2-8 hours'
        }
    }

    It 'returns the compliance result' {
        Mock -ModuleName Maester Test-MdePolicyCompliance { @{ IsCompliant = $false } }

        Test-MtMdeSignatureUpdateInterval -MaximumSignatureUpdateIntervalHours 8 | Should -BeFalse
    }

    It 'is skipped without reading policies when the minimum is greater than the maximum' {
        Test-MtMdeSignatureUpdateInterval -MinimumSignatureUpdateIntervalHours 6 -MaximumSignatureUpdateIntervalHours 2 | Should -BeNullOrEmpty

        Should -Invoke Get-MdePolicyConfiguration -ModuleName Maester -Times 0 -Exactly
        Should -Invoke Test-MdePolicyCompliance -ModuleName Maester -Times 0 -Exactly
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -like '*greater than*'
        }
    }

    It 'rejects <Name> = <Value>, outside 1 to 24 hours' -ForEach @(
        @{ Name = 'MinimumSignatureUpdateIntervalHours'; Value = 0 }
        @{ Name = 'MaximumSignatureUpdateIntervalHours'; Value = 25 }
    ) {
        $arguments = @{ $Name = $Value }
        { Test-MtMdeSignatureUpdateInterval @arguments } | Should -Throw
    }
}
