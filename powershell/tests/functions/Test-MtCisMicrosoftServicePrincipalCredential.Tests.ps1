Describe 'Test-MtCisMicrosoftServicePrincipalCredential (CIS M365 v8.0.0 5.1.5.8)' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force -WarningAction SilentlyContinue
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name Test-MtCisMicrosoftServicePrincipalCredential
    }

    BeforeEach {
        $script:sps = @(
            [pscustomobject]@{ id = '1'; appId = '00000002-0000-0ff1-ce00-000000000000'; displayName = 'Office 365 Exchange Online'; passwordCredentials = @(); keyCredentials = @() }
            [pscustomobject]@{ id = '2'; appId = '00000003-0000-0ff1-ce00-000000000000'; displayName = 'Office 365 SharePoint Online'; passwordCredentials = @(); keyCredentials = @() }
        )
        Mock -ModuleName Maester Invoke-MtGraphRequest { $script:sps }
        Mock -ModuleName Maester Add-MtTestResultDetail { }
    }

    It 'passes when no Microsoft-owned service principal has a credential' {
        Test-MtCisMicrosoftServicePrincipalCredential | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { -not $Investigate }
    }

    It 'fails a password credential on Exchange Online' {
        $script:sps[0].passwordCredentials = @([pscustomobject]@{ keyId = 'k1'; endDateTime = '2027-01-01' })
        Test-MtCisMicrosoftServicePrincipalCredential | Should -BeFalse
    }

    It 'fails an expired certificate on Exchange Online' {
        $script:sps[0].keyCredentials = @([pscustomobject]@{ keyId = 'k2'; type = 'AsymmetricX509Cert'; endDateTime = '2020-01-01' })
        Test-MtCisMicrosoftServicePrincipalCredential | Should -BeFalse
    }

    It 'asks for investigation for a certificate on SharePoint Online only' {
        $script:sps[1].keyCredentials = @([pscustomobject]@{ keyId = 'k3'; type = 'AsymmetricX509Cert'; endDateTime = '2027-01-01' })
        Test-MtCisMicrosoftServicePrincipalCredential | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Investigate }
    }

    It 'fails a password on SharePoint Online' {
        $script:sps[1].passwordCredentials = @([pscustomobject]@{ keyId = 'k4'; endDateTime = '2027-01-01' })
        Test-MtCisMicrosoftServicePrincipalCredential | Should -BeFalse
    }

    It 'skips when no service principal is returned' {
        $script:sps = @()
        Test-MtCisMicrosoftServicePrincipalCredential | Should -BeNullOrEmpty
    }
}
