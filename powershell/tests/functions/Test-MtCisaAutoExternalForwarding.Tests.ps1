BeforeAll {
    Import-Module (Join-Path -Path $PSScriptRoot -ChildPath '..' -AdditionalChildPath '..', 'Maester.psd1') -Force -WarningAction SilentlyContinue
    . (Join-Path -Path $PSScriptRoot -ChildPath '..' -AdditionalChildPath 'helpers', 'Use-MtModuleFunction.ps1')
    Use-MtModuleFunction -Name Test-MtCisaAutoExternalForwarding

    function New-TestRemoteDomain {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test helper that only builds test data.')]
        param(
            [string] $Name,
            [string] $DomainName,
            [bool] $AutoForwardEnabled = $false
        )

        if ([string]::IsNullOrWhiteSpace($Name)) {
            $Name = $DomainName
        }
        [pscustomobject]@{
            Name               = $Name
            DomainName         = $DomainName
            AutoForwardEnabled = $AutoForwardEnabled
        }
    }
}

Describe 'Test-MtCisaAutoExternalForwarding' {
    BeforeEach {
        $script:remoteDomains = @()
        Mock -ModuleName Maester Get-MtExo {
            $script:remoteDomains
        } -ParameterFilter {
            $Request -eq 'RemoteDomain'
        }
        Mock -ModuleName Maester Add-MtTestResultDetail {}
    }

    It 'passes when every remote domain disables automatic forwarding' {
        $script:remoteDomains = @(
            New-TestRemoteDomain -Name 'Default' -DomainName '*'
            New-TestRemoteDomain -Name 'Specific domain' -DomainName 'specific.example'
        )

        Test-MtCisaAutoExternalForwarding | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Result -like 'Well done.*' -and
            $Result -like '*Disabled*' -and
            $Result -like '*✅ Pass*' -and
            $Result -notlike '*Warning:*'
        }
    }

    It 'passes when every forwarding remote domain is approved' {
        $script:remoteDomains = @(
            New-TestRemoteDomain -Name 'Default' -DomainName '*'
            New-TestRemoteDomain -Name 'First partner' -DomainName 'partner.example' -AutoForwardEnabled $true
            New-TestRemoteDomain -Name 'Second partner' -DomainName 'service.example' -AutoForwardEnabled $true
        )

        Test-MtCisaAutoExternalForwarding -AllowedForwardingDomains @(
            'partner.example',
            'service.example'
        ) | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Result -like 'Well done.*' -and
            $Result -like '*partner.example*' -and
            $Result -like '*service.example*' -and
            $Result -like '*Enabled (approved)*'
        }
    }

    It 'fails when an unapproved forwarding remote domain remains' {
        $script:remoteDomains = @(
            New-TestRemoteDomain -Name 'Approved partner' -DomainName 'partner.example' -AutoForwardEnabled $true
            New-TestRemoteDomain -Name 'Unapproved partner' -DomainName 'unapproved.example' -AutoForwardEnabled $true
        )

        Test-MtCisaAutoExternalForwarding -AllowedForwardingDomains 'partner.example' | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Result -like '*Enabled (approved)*' -and
            $Result -like '*Enabled (not approved)*' -and
            $Result -like '*unapproved.example*' -and
            $Result -like '*❌ Fail*'
        }
    }

    It 'matches an approved remote domain without case sensitivity' {
        $script:remoteDomains = @(
            New-TestRemoteDomain -Name 'Approved partner' -DomainName 'Partner.Example' -AutoForwardEnabled $true
        )

        Test-MtCisaAutoExternalForwarding -AllowedForwardingDomains 'partner.example' | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Result -like '*Enabled (approved)*'
        }
    }

    It 'does not allow-list the forwarding default remote domain and warns about the configuration' {
        $script:remoteDomains = @(
            New-TestRemoteDomain -Name 'Default' -DomainName '*' -AutoForwardEnabled $true
        )

        Test-MtCisaAutoExternalForwarding -AllowedForwardingDomains '*' | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Result -like '*Warning:*' -and
            $Result -like '*default remote domain*' -and
            $Result -like '*❌ Fail*'
        }
    }

    It 'warns when an inactive default-domain exclusion is ignored' {
        $script:remoteDomains = @(
            New-TestRemoteDomain -Name 'Default' -DomainName '*'
            New-TestRemoteDomain -Name 'Approved partner' -DomainName 'partner.example' -AutoForwardEnabled $true
        )

        Test-MtCisaAutoExternalForwarding -AllowedForwardingDomains @(
            '*',
            'partner.example',
            'unused.example'
        ) | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Result -like 'Well done.*' -and
            $Result -like '*Warning:*' -and
            $Result -notlike '*disable automatic forwarding for the Default remote domain*'
        }
    }

    It 'does not treat an approved parent domain as a wildcard approval' {
        $script:remoteDomains = @(
            New-TestRemoteDomain -Name 'Subdomain' -DomainName 'mail.partner.example' -AutoForwardEnabled $true
        )

        Test-MtCisaAutoExternalForwarding -AllowedForwardingDomains 'partner.example' | Should -BeFalse
    }

    It 'errors instead of passing when no remote domains are returned' {
        $script:remoteDomains = @()

        { Test-MtCisaAutoExternalForwarding } | Should -Throw '*did not return any remote domains*'
    }

    It 'errors when <PropertyName> is missing' -ForEach @(
        @{
            PropertyName = 'DomainName'
            Domain       = [pscustomobject]@{ Name = 'Default'; AutoForwardEnabled = $false }
        }
        @{
            PropertyName = 'AutoForwardEnabled'
            Domain       = [pscustomobject]@{ Name = 'Default'; DomainName = '*' }
        }
    ) {
        $script:remoteDomains = @($Domain)

        { Test-MtCisaAutoExternalForwarding } | Should -Throw "*$PropertyName*"
    }

    It 'binds the approved domains from TestSettings parameters' {
        $script:remoteDomains = @(
            New-TestRemoteDomain -Name 'Approved partner' -DomainName 'partner.example' -AutoForwardEnabled $true
        )
        $config = [pscustomobject]@{
            Environment  = [pscustomobject]@{
                Services = [pscustomobject]@{ ExchangeOnline = $true }
            }
            TestSettings = @(
                [pscustomobject]@{
                    Id         = 'CISA.MS.EXO.1.1'
                    Parameters = [pscustomobject]@{
                        AllowedForwardingDomains = @('partner.example')
                    }
                }
            )
        }

        $row = Invoke-MtTest -Id 'CISA.MS.EXO.1.1' -Config $config 3>$null 6>$null
        $row.Result | Should -Be 'Passed'
        $parameter = $row.Parameters | Where-Object Name -EQ 'AllowedForwardingDomains'
        $parameter.Value | Should -Be @('partner.example')
        $parameter.Source | Should -Be 'Config'
    }
}
