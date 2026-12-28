Describe 'Test-MtAdDcSmbv311EnabledCount' -Tag 'Unit' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name Test-MtAdDcSmbv311EnabledCount

        function New-TestSmbConfiguration {
            param([string] $Name, [bool] $Smb311)
            [pscustomobject]@{
                DCName                   = $Name
                EnableSMB1Protocol       = $false
                EnableSMB2Protocol       = $true
                EnableSMB3_1_1Protocol   = $Smb311
                EnableSecuritySignature  = $true
                RequireSecuritySignature = $true
            }
        }

        Mock -ModuleName Maester Get-MtADDomainState { $script:DomainState }
        Mock -ModuleName Maester Add-MtTestResultDetail {}
    }

    It 'counts the domain controllers that have SMBv3.1.1 enabled' {
        $script:DomainState = @{
            DomainControllers = @(
                [pscustomobject]@{ Name = 'DC01'; DnsHostName = 'dc01.contoso.com' }
                [pscustomobject]@{ Name = 'DC02'; DnsHostName = 'dc02.contoso.com' }
            )
            SmbConfigurations = @(
                New-TestSmbConfiguration -Name 'dc01.contoso.com' -Smb311 $true
                New-TestSmbConfiguration -Name 'dc02.contoso.com' -Smb311 $false
            )
        }

        Test-MtAdDcSmbv311EnabledCount | Should -BeTrue

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            -not $Investigate -and
            $Result -like '*| DCs with SMBv3.1.1 Enabled | 1 |*' -and
            $Result -like '*| DCs with SMBv3.1.1 Enabled | dc01.contoso.com |*' -and
            $Result -notlike '*DCs not read*'
        }
    }

    It 'names a domain controller that could not be read and asks for a review' {
        $script:DomainState = @{
            DomainControllers = @(
                [pscustomobject]@{ Name = 'DC01'; DnsHostName = 'dc01.contoso.com' }
                [pscustomobject]@{ Name = 'DC02'; DnsHostName = 'dc02.contoso.com' }
            )
            SmbConfigurations = @(New-TestSmbConfiguration -Name 'dc01.contoso.com' -Smb311 $true)
        }

        Test-MtAdDcSmbv311EnabledCount | Should -BeTrue

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Investigate -and
            $Result -like '*could not be read*' -and
            $Result -like '*| DCs not read | dc02.contoso.com |*'
        }
    }

    It 'counts a domain controller as read when <Case>' -ForEach @(
        @{ Case = 'it was read under its short name and the list has its DNS host name'; Dc = @{ Name = 'DC02'; DnsHostName = 'dc02.contoso.com' }; ReadAs = 'DC02' }
        @{ Case = 'it was read under its DNS host name and the list has only its name'; Dc = @{ Name = 'DC02'; DnsHostName = $null }; ReadAs = 'dc02.contoso.com' }
        @{ Case = 'the read name differs from its DNS host name only in case'; Dc = @{ Name = 'DC02'; DnsHostName = 'DC02.contoso.com' }; ReadAs = 'dc02.contoso.com' }
    ) {
        $script:DomainState = @{
            DomainControllers = @(
                [pscustomobject]@{ Name = 'DC01'; DnsHostName = 'dc01.contoso.com' }
                [pscustomobject]$Dc
            )
            SmbConfigurations = @(
                New-TestSmbConfiguration -Name 'dc01.contoso.com' -Smb311 $true
                New-TestSmbConfiguration -Name $ReadAs -Smb311 $false
            )
        }

        Test-MtAdDcSmbv311EnabledCount | Should -BeTrue

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            -not $Investigate -and
            $Result -notlike '*DCs not read*'
        }
    }

    It 'skips when Active Directory is not connected' {
        $script:DomainState = $null

        Test-MtAdDcSmbv311EnabledCount | Should -BeNullOrEmpty

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $SkippedBecause -eq 'NotConnectedActiveDirectory'
        }
    }

    It 'returns no result when no SMB configuration could be read' {
        $script:DomainState = @{ SmbConfigurations = @() }

        Test-MtAdDcSmbv311EnabledCount | Should -BeNullOrEmpty
    }
}
