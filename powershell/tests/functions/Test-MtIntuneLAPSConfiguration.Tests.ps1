Describe 'Test-MtIntuneLAPSConfiguration (MT.1177)' {
    BeforeAll {
        Import-Module $PSScriptRoot/../../Maester.psd1 -Force
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        # Check functions that became native tests are not exported.
        Use-MtModuleFunction -Name Test-MtIntuneLAPSConfiguration

        function Get-TestLapsSettings {
            param([string] $Complexity)

            $prefix = 'device_vendor_msft_laps_policies'
            @(
                @{ settingInstance = @{ settingDefinitionId = "${prefix}_backupdirectory"; choiceSettingValue = @{ value = "${prefix}_backupdirectory_1" } } }
                @{ settingInstance = @{ settingDefinitionId = "${prefix}_passwordcomplexity"; choiceSettingValue = @{ value = "${prefix}_passwordcomplexity_$Complexity" } } }
                @{ settingInstance = @{ settingDefinitionId = "${prefix}_passwordlength"; simpleSettingValue = @{ value = 20 } } }
                @{ settingInstance = @{ settingDefinitionId = "${prefix}_postauthenticationactions"; choiceSettingValue = @{ value = "${prefix}_postauthenticationactions_3" } } }
            )
        }
    }

    BeforeEach {
        $script:TestResult = $null
        Mock -ModuleName Maester Add-MtTestResultDetail {
            param($Result, $SkippedBecause, $SkippedError)
            $script:TestResult = $Result
        }
    }

    Context 'PasswordComplexity values' {
        BeforeEach {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                param($RelativeUri)
                if ($RelativeUri -like '*/settings*') {
                    return @(Get-TestLapsSettings -Complexity $script:Complexity)
                }
                return @([pscustomobject]@{
                        id                = 'p1'
                        name              = 'LAPS'
                        templateReference = [pscustomobject]@{ templateId = 'adc46e5a-f4aa-4ff6-aeff-4f27bc525796_1' }
                    })
            }
        }

        It 'passes complexity <Value> and labels it "<Label>"' -ForEach @(
            @{ Value = '4'; Label = 'Large + small + numbers + special' }
            @{ Value = '5'; Label = 'improved readability' }
        ) {
            $script:Complexity = $Value
            Test-MtIntuneLAPSConfiguration | Should -BeTrue
            $script:TestResult | Should -Match ([regex]::Escape($Label))
        }

        It 'labels passphrase value <Value> as a passphrase and does not count it as four-class' -ForEach @(
            @{ Value = '6' }
            @{ Value = '7' }
            @{ Value = '8' }
        ) {
            $script:Complexity = $Value
            Test-MtIntuneLAPSConfiguration | Should -BeFalse
            $script:TestResult | Should -Match 'Passphrase'
            $script:TestResult | Should -Not -Match 'improved'
        }

        It 'shows an unknown complexity value as its number' {
            $script:Complexity = '9'
            Test-MtIntuneLAPSConfiguration | Should -BeFalse
            $script:TestResult | Should -Match '\| Unknown value \(9\) \|'
        }
    }
}
