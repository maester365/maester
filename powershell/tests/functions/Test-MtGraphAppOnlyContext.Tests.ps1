# Test-MtGraphAppOnlyContext: which Graph connections act as an application.
BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
}

Describe 'Test-MtGraphAppOnlyContext' {
    It 'is <Expected> for <Name>' -ForEach @(
        @{ Name = 'a certificate or secret sign-in'; Context = @{ AuthType = 'AppOnly' }; Expected = $true }
        @{ Name = 'an interactive sign-in'; Context = @{ AuthType = 'Delegated'; Account = 'admin@contoso.example' }; Expected = $false }
        @{ Name = 'an app access token'; Context = @{ AuthType = 'UserProvidedAccessToken'; Account = $null }; Expected = $true }
        @{ Name = 'a user access token'; Context = @{ AuthType = 'UserProvidedAccessToken'; Account = 'admin@contoso.example' }; Expected = $false }
        @{ Name = 'no connection'; Context = $null; Expected = $false }
    ) {
        InModuleScope Maester -Parameters @{ Context = $Context } {
            param($Context)
            Test-MtGraphAppOnlyContext -Context $Context
        } | Should -Be $Expected
    }
}
