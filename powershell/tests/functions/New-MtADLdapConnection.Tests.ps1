#Requires -Modules @{ ModuleName='Pester'; ModuleVersion='5.0.0' }

Describe 'New-MtADLdapConnection' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force -ErrorAction Stop
    }

    AfterEach {
        InModuleScope Maester {
            $__MtSession.ADConnection = $null
            $__MtSession.ADCredential = $null
        }
    }

    It 'throws when Active Directory is not connected' {
        InModuleScope Maester {
            $__MtSession.ADConnection = $null
            Mock Test-MtConnection { $false }
            { New-MtADLdapConnection } | Should -Throw '*Connect-Maester -Service ActiveDirectory*'
        }
    }

    It 'throws when the connection was not validated' {
        InModuleScope Maester {
            $__MtSession.ADConnection = [ordered]@{ ProtocolValidated = $false; ResolvedServer = 'dc01.contoso.com' }
            Mock Test-MtConnection { $true }
            Mock New-MtAdProtocolConnection { throw 'should not be called' }
            { New-MtADLdapConnection } | Should -Throw '*Connect-Maester -Service ActiveDirectory*'
            Should -Invoke New-MtAdProtocolConnection -Times 0
        }
    }

    It 'opens the connection from the validated evidence and returns its metadata without the credential' {
        InModuleScope Maester {
            $__MtSession.ADConnection = [ordered]@{
                Connected                  = $true
                ProtocolValidated          = $true
                ResolvedServer             = 'dc01.contoso.com'
                ResolvedDomain             = 'contoso.com'
                ResolvedForest             = 'contoso.com'
                DefaultNamingContext       = 'DC=contoso,DC=com'
                ConfigurationNamingContext = 'CN=Configuration,DC=contoso,DC=com'
                SchemaNamingContext        = 'CN=Schema,CN=Configuration,DC=contoso,DC=com'
                TlsMode                    = 'Ldaps'
                AuthenticationMode         = 'Kerberos'
            }
            $password = [securestring]::new()
            foreach ($character in 'not-a-real-password'.ToCharArray()) { $password.AppendChar($character) }
            $__MtSession.ADCredential = [pscredential]::new('CONTOSO\reader', $password)
            Mock Test-MtConnection { $true }
            Mock New-MtAdProtocolConnection { 'bound-connection' }

            $result = New-MtADLdapConnection

            Should -Invoke New-MtAdProtocolConnection -Times 1 -ParameterFilter { $ProtocolEvidence.ResolvedServer -eq 'dc01.contoso.com' }
            $result.Connection | Should -Be 'bound-connection'
            $result.Server | Should -Be 'dc01.contoso.com'
            $result.DefaultNamingContext | Should -Be 'DC=contoso,DC=com'
            $result.TlsMode | Should -Be 'Ldaps'
            $result.AuthenticationMode | Should -Be 'Kerberos'
            $result.Account | Should -Be 'CONTOSO\reader'
            $result.PSObject.Properties.Name | Should -Not -Contain 'Credential'
            ($result | ConvertTo-Json -Depth 3) | Should -Not -Match 'not-a-real-password'
        }
    }

    It 'opens nothing with -MetadataOnly' {
        InModuleScope Maester {
            Mock Test-MtConnection { $true }
            Mock New-MtAdProtocolConnection { 'bound-connection' }
            $__MtSession.ADConnection = [ordered]@{ ProtocolValidated = $true; ResolvedServer = 'dc01.contoso.com'; TlsMode = 'Ldaps'; AuthenticationMode = 'Negotiate' }
            $result = New-MtADLdapConnection -MetadataOnly
            Should -Invoke New-MtAdProtocolConnection -Times 0
            $result.Connection | Should -BeNullOrEmpty
            $result.ConnectionId | Should -Be (New-MtADLdapConnection).ConnectionId
        }
    }

    It 'reports the server a plaintext connection binds to' {
        InModuleScope Maester {
            Mock Test-MtConnection { $true }
            $__MtSession.ADConnection = [ordered]@{ ProtocolValidated = $true; ResolvedServer = 'dc01.contoso.com'; RequestedServer = 'dc02.contoso.com'
                TlsMode = 'None'; AllowPlaintextPassword = $true; AuthenticationMode = 'Basic' }
            (New-MtADLdapConnection -MetadataOnly).Server | Should -Be 'dc02.contoso.com'
        }
    }

    It 'gives a new ConnectionId after Active Directory is connected again' {
        InModuleScope Maester {
            Mock Test-MtConnection { $true }
            Mock New-MtAdProtocolConnection { 'bound-connection' }
            $state = { [ordered]@{ ProtocolValidated = $true; ResolvedServer = 'dc01.contoso.com'; TlsMode = 'Ldaps'; AuthenticationMode = 'Negotiate' } }
            $__MtSession.ADConnection = & $state
            $first = (New-MtADLdapConnection).ConnectionId
            (New-MtADLdapConnection).ConnectionId | Should -Be $first
            $__MtSession.ADConnection = & $state
            (New-MtADLdapConnection).ConnectionId | Should -Not -Be $first
        }
    }
}
