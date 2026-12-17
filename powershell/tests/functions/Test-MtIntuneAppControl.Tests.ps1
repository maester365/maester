Describe 'App Control for Business uploaded XML (MT.1179, MT.1180)' {
    BeforeAll {
        Import-Module $PSScriptRoot/../../Maester.psd1 -Force
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        # Check functions that became native tests are not exported.
        Use-MtModuleFunction -Name Test-MtIntuneAppControl, Test-MtIntuneManagedInstallerRules

        function New-TestSiPolicy {
            param([string[]] $Option = @(), [string] $PolicyType = 'Base Policy')
            $rules = ($Option | ForEach-Object { "<Rule><Option>$_</Option></Rule>" }) -join ''
            "<?xml version=`"1.0`" encoding=`"utf-8`"?><SiPolicy xmlns=`"urn:schemas-microsoft-com:sipolicy`" PolicyType=`"$PolicyType`"><VersionEx>10.0.0.0</VersionEx><Rules>$rules</Rules></SiPolicy>"
        }

        function New-TestUploadSetting {
            param([string] $Xml)
            $prefix = 'device_vendor_msft_policy_config_applicationcontrolv2'
            @(@{ settingInstance = @{
                        settingDefinitionId = "${prefix}_buildoptions"
                        choiceSettingValue  = @{
                            value    = "${prefix}_buildoptions_upload_xml_selected"
                            children = @(@{ settingDefinitionId = "${prefix}_xmlupload"; simpleSettingValue = @{ value = $Xml } })
                        }
                    } })
        }

        function New-TestBuiltInSetting {
            param([bool] $Audit, [bool] $ManagedInstaller)
            $prefix = 'device_vendor_msft_policy_config_applicationcontrolv2'
            $state = { param($On) if ($On) { 'enabled' } else { 'disabled' } }
            @(@{ settingInstance = @{
                        settingDefinitionId = "${prefix}_buildoptions"
                        choiceSettingValue  = @{
                            value    = "${prefix}_buildoptions_built_in_controls_selected"
                            children = @(
                                @{ settingDefinitionId = "${prefix}_auditmode"; choiceSettingValue = @{ value = "${prefix}_auditmode_$(& $state $Audit)" } }
                                @{ settingDefinitionId = "${prefix}_trustappsfrommanagedinstaller"; choiceSettingValue = @{ value = "${prefix}_trustappsfrommanagedinstaller_$(& $state $ManagedInstaller)" } }
                            )
                        }
                    } })
        }
    }

    BeforeEach {
        $script:TestResult = $null
        $script:Settings = @()
        Mock -ModuleName Maester Add-MtTestResultDetail {
            param($Result, $SkippedBecause, $SkippedError)
            $script:TestResult = $Result
        }
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            param($RelativeUri)
            if ($RelativeUri -like '*/settings*') { return @($script:Settings) }
            return @([pscustomobject]@{ id = 'p1'; name = 'App Control'; templateReference = [pscustomobject]@{ templateFamily = 'endpointSecurityApplicationControl' } })
        }
    }

    Context 'ConvertFrom-MtAppControlPolicyXml' {
        It 'reads the policy type and rule options of a policy XML' {
            InModuleScope Maester -Parameters @{ Xml = (New-TestSiPolicy -Option 'Enabled:Audit Mode', 'Enabled:Managed Installer', 'Enabled:Intelligent Security Graph Authorization') } {
                param($Xml)
                $policy = ConvertFrom-MtAppControlPolicyXml -Xml $Xml
                $policy.IsValid | Should -BeTrue
                $policy.PolicyType | Should -Be 'Base Policy'
                $policy.AuditMode | Should -BeTrue
                $policy.ManagedInstaller | Should -BeTrue
                $policy.IntelligentSecurityGraph | Should -BeTrue
            }
        }

        It 'returns IsValid false for <Case>' -ForEach @(
            @{ Case = 'an empty payload'; Xml = '' }
            @{ Case = 'text that is not XML'; Xml = 'not a policy' }
            @{ Case = 'XML that is not an App Control policy'; Xml = '<AppLockerPolicy Version="1" />' }
            @{ Case = 'XML with a DTD'; Xml = '<?xml version="1.0"?><!DOCTYPE SiPolicy [<!ENTITY e "x">]><SiPolicy>&e;</SiPolicy>' }
        ) {
            InModuleScope Maester -Parameters @{ Xml = $Xml } {
                param($Xml)
                (ConvertFrom-MtAppControlPolicyXml -Xml $Xml).IsValid | Should -BeFalse
            }
        }
    }

    Context 'MT.1179' {
        It 'passes an uploaded base policy without the audit mode option' {
            $script:Settings = New-TestUploadSetting -Xml (New-TestSiPolicy -Option 'Enabled:Managed Installer')
            Test-MtIntuneAppControl | Should -BeTrue
            $script:TestResult | Should -Match '\| App Control \| XML upload \| Base policy \| Disabled \(enforcing\) \| Enabled \| Disabled \|'
        }

        It 'fails an uploaded base policy with the audit mode option' {
            $script:Settings = New-TestUploadSetting -Xml (New-TestSiPolicy -Option 'Enabled:Audit Mode')
            Test-MtIntuneAppControl | Should -BeFalse
            $script:TestResult | Should -Match 'Enabled \(audit only\)'
        }

        It 'fails an uploaded <Case>' -ForEach @(
            @{ Case = 'supplemental policy'; Xml = $null; Label = 'Supplemental policy' }
            @{ Case = 'XML that cannot be read'; Xml = 'not a policy'; Label = 'Unreadable' }
            @{ Case = 'empty XML'; Xml = ''; Label = 'Empty' }
        ) {
            if ($null -eq $Xml) { $Xml = New-TestSiPolicy -PolicyType 'Supplemental Policy' }
            $script:Settings = New-TestUploadSetting -Xml $Xml
            Test-MtIntuneAppControl | Should -BeFalse
            $script:TestResult | Should -Match "\| XML upload \| $Label \|"
        }

        It 'still passes built-in controls in enforce mode' {
            $script:Settings = New-TestBuiltInSetting -Audit $false -ManagedInstaller $true
            Test-MtIntuneAppControl | Should -BeTrue
        }
    }

    Context 'MT.1180' {
        It 'passes an uploaded base policy in enforce mode with the managed installer option' {
            $script:Settings = New-TestUploadSetting -Xml (New-TestSiPolicy -Option 'Enabled:Managed Installer')
            Test-MtIntuneManagedInstallerRules | Should -BeTrue
        }

        It 'fails an uploaded base policy <Case>' -ForEach @(
            @{ Case = 'without the managed installer option'; Option = @() }
            @{ Case = 'in audit mode'; Option = @('Enabled:Audit Mode', 'Enabled:Managed Installer') }
        ) {
            $script:Settings = New-TestUploadSetting -Xml (New-TestSiPolicy -Option $Option)
            Test-MtIntuneManagedInstallerRules | Should -BeFalse
        }

        It 'fails a supplemental policy with the managed installer option' {
            $script:Settings = New-TestUploadSetting -Xml (New-TestSiPolicy -Option 'Enabled:Managed Installer' -PolicyType 'Supplemental Policy')
            Test-MtIntuneManagedInstallerRules | Should -BeFalse
            $script:TestResult | Should -Match 'empty, unreadable or a supplemental policy'
        }
    }
}
