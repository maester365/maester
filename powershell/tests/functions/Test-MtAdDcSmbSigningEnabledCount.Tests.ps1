Describe 'Test-MtAdDcSmbSigningEnabledCount' -Tag 'Unit' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name Test-MtAdDcSmbSigningEnabledCount

        function New-TestSmbConfiguration {
            param([string] $Name, [bool] $Enable, [bool] $Require)
            [pscustomobject]@{
                DCName                   = $Name
                EnableSMB1Protocol       = $false
                EnableSMB2Protocol       = $true
                EnableSMB3_1_1Protocol   = $true
                EnableSecuritySignature  = $Enable
                RequireSecuritySignature = $Require
            }
        }

        Mock -ModuleName Maester Get-MtADDomainState { $script:DomainState }
        Mock -ModuleName Maester Add-MtTestResultDetail {}
    }

    It 'returns <Expected> when RequireSecuritySignature is <Require> and EnableSecuritySignature is <Enable>' -ForEach @(
        @{ Require = $true; Enable = $true; Expected = $true }
        @{ Require = $true; Enable = $false; Expected = $true }
        @{ Require = $false; Enable = $true; Expected = $false }
        @{ Require = $false; Enable = $false; Expected = $false }
    ) {
        $script:DomainState = @{ SmbConfigurations = @(New-TestSmbConfiguration -Name 'DC01' -Enable $Enable -Require $Require) }

        Test-MtAdDcSmbSigningEnabledCount | Should -Be $Expected
    }

    It 'fails and names only the domain controllers that do not require signing' {
        $script:DomainState = @{
            SmbConfigurations = @(
                New-TestSmbConfiguration -Name 'DC01' -Enable $false -Require $true
                New-TestSmbConfiguration -Name 'DC02' -Enable $true -Require $false
            )
        }

        Test-MtAdDcSmbSigningEnabledCount | Should -BeFalse

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Result -like '*| DCs with Signing Required | 1 |*' -and
            $Result -like '*| DCs not requiring Signing | DC02 |*' -and
            $Result -notlike '*DCs not requiring Signing | DC01*'
        }
    }

    It 'skips when Active Directory is not connected' {
        $script:DomainState = $null

        Test-MtAdDcSmbSigningEnabledCount | Should -BeNullOrEmpty

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $SkippedBecause -eq 'NotConnectedActiveDirectory'
        }
    }

    It 'returns no result when no SMB configuration could be read' {
        $script:DomainState = @{ SmbConfigurations = @() }

        Test-MtAdDcSmbSigningEnabledCount | Should -BeNullOrEmpty
    }
}
