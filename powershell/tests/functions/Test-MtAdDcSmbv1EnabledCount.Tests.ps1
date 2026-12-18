Describe 'Test-MtAdDcSmbv1EnabledCount' -Tag 'Unit' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name Test-MtAdDcSmbv1EnabledCount

        function New-TestSmbConfiguration {
            param([string] $Name, [bool] $Smb1)
            [pscustomobject]@{
                DCName                   = $Name
                EnableSMB1Protocol       = $Smb1
                EnableSMB2Protocol       = $true
                EnableSMB3_1_1Protocol   = $true
                EnableSecuritySignature  = $true
                RequireSecuritySignature = $true
            }
        }

        Mock -ModuleName Maester Get-MtADDomainState { $script:DomainState }
        Mock -ModuleName Maester Add-MtTestResultDetail {}
    }

    It 'passes when SMBv1 is disabled on every domain controller' {
        $script:DomainState = @{
            DomainControllers = @(
                [pscustomobject]@{ Name = 'DC01'; DnsHostName = 'dc01.contoso.com' }
                [pscustomobject]@{ Name = 'DC02'; DnsHostName = 'dc02.contoso.com' }
            )
            SmbConfigurations = @(
                New-TestSmbConfiguration -Name 'dc01.contoso.com' -Smb1 $false
                New-TestSmbConfiguration -Name 'dc02.contoso.com' -Smb1 $false
            )
        }

        Test-MtAdDcSmbv1EnabledCount | Should -BeTrue

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            -not $Investigate -and
            $Result -like '*Secure Configuration*' -and
            $Result -notlike '*DCs not read*'
        }
    }

    It 'fails and names the domain controllers that have SMBv1 enabled' {
        $script:DomainState = @{
            DomainControllers = @(
                [pscustomobject]@{ Name = 'DC01'; DnsHostName = 'dc01.contoso.com' }
                [pscustomobject]@{ Name = 'DC02'; DnsHostName = 'dc02.contoso.com' }
            )
            SmbConfigurations = @(
                New-TestSmbConfiguration -Name 'dc01.contoso.com' -Smb1 $false
                New-TestSmbConfiguration -Name 'dc02.contoso.com' -Smb1 $true
            )
        }

        Test-MtAdDcSmbv1EnabledCount | Should -BeFalse

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            -not $Investigate -and
            $Result -like '*| DCs with SMBv1 Enabled | dc02.contoso.com |*'
        }
    }

    It 'asks for a review instead of passing when a domain controller could not be read' {
        $script:DomainState = @{
            DomainControllers = @(
                [pscustomobject]@{ Name = 'DC01'; DnsHostName = 'dc01.contoso.com' }
                [pscustomobject]@{ Name = 'DC02'; DnsHostName = 'dc02.contoso.com' }
            )
            SmbConfigurations = @(New-TestSmbConfiguration -Name 'dc01.contoso.com' -Smb1 $false)
        }

        Test-MtAdDcSmbv1EnabledCount | Should -BeTrue

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Investigate -and
            $Result -like '*could not be read*' -and
            $Result -like '*| DCs not read | dc02.contoso.com |*' -and
            $Result -notlike '*Secure Configuration*'
        }
    }

    It 'fails and also names an unread domain controller when a read one has SMBv1 enabled' {
        $script:DomainState = @{
            DomainControllers = @(
                [pscustomobject]@{ Name = 'DC01'; DnsHostName = 'dc01.contoso.com' }
                [pscustomobject]@{ Name = 'DC02'; DnsHostName = 'dc02.contoso.com' }
            )
            SmbConfigurations = @(New-TestSmbConfiguration -Name 'dc01.contoso.com' -Smb1 $true)
        }

        Test-MtAdDcSmbv1EnabledCount | Should -BeFalse

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            -not $Investigate -and
            $Result -like '*| DCs not read | dc02.contoso.com |*' -and
            $Result -like '*| DCs with SMBv1 Enabled | dc01.contoso.com |*'
        }
    }

    It 'uses the name of a domain controller that has no DNS host name' {
        $script:DomainState = @{
            DomainControllers = @(
                [pscustomobject]@{ Name = 'DC01'; DnsHostName = 'dc01.contoso.com' }
                [pscustomobject]@{ Name = 'DC02'; DnsHostName = $null }
            )
            SmbConfigurations = @(New-TestSmbConfiguration -Name 'dc01.contoso.com' -Smb1 $false)
        }

        Test-MtAdDcSmbv1EnabledCount | Should -BeTrue

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Investigate -and $Result -like '*| DCs not read | DC02 |*'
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
                New-TestSmbConfiguration -Name 'dc01.contoso.com' -Smb1 $false
                New-TestSmbConfiguration -Name $ReadAs -Smb1 $false
            )
        }

        Test-MtAdDcSmbv1EnabledCount | Should -BeTrue

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            -not $Investigate -and
            $Result -like '*Secure Configuration*' -and
            $Result -notlike '*DCs not read*'
        }
    }

    It 'matches two domain controllers that share a short name only on their DNS host names' {
        $script:DomainState = @{
            DomainControllers = @(
                [pscustomobject]@{ Name = 'DC01'; DnsHostName = 'dc01.east.contoso.com' }
                [pscustomobject]@{ Name = 'DC01'; DnsHostName = 'dc01.west.contoso.com' }
            )
            SmbConfigurations = @(
                New-TestSmbConfiguration -Name 'DC01' -Smb1 $false
                New-TestSmbConfiguration -Name 'dc01.east.contoso.com' -Smb1 $false
            )
        }

        Test-MtAdDcSmbv1EnabledCount | Should -BeTrue

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Investigate -and
            $Result -like '*| DCs not read | dc01.west.contoso.com |*'
        }
    }

    It 'does not match two different DNS host names that have the same first label' {
        $script:DomainState = @{
            DomainControllers = @(
                [pscustomobject]@{ Name = 'DC01'; DnsHostName = 'dc01.contoso.com' }
                [pscustomobject]@{ Name = 'DC02'; DnsHostName = 'dc02.west.contoso.com' }
            )
            SmbConfigurations = @(
                New-TestSmbConfiguration -Name 'dc01.contoso.com' -Smb1 $false
                New-TestSmbConfiguration -Name 'dc02.east.contoso.com' -Smb1 $false
            )
        }

        Test-MtAdDcSmbv1EnabledCount | Should -BeTrue

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Investigate -and
            $Result -like '*| DCs not read | dc02.west.contoso.com |*'
        }
    }

    It 'skips when Active Directory is not connected' {
        $script:DomainState = $null

        Test-MtAdDcSmbv1EnabledCount | Should -BeNullOrEmpty

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $SkippedBecause -eq 'NotConnectedActiveDirectory'
        }
    }

    It 'returns no result when no SMB configuration could be read' {
        $script:DomainState = @{ SmbConfigurations = @() }

        Test-MtAdDcSmbv1EnabledCount | Should -BeNullOrEmpty
    }
}
