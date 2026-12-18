[Diagnostics.CodeAnalysis.SuppressMessageAttribute(
    'PSAvoidUsingConvertToSecureStringWithPlainText',
    '',
    Justification = 'Test fixtures use fake passwords for mock credential creation; no real secrets are involved.'
)]
param()

BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force

    $script:createdStubs = @()
    foreach ($cmd in 'Resolve-DnsName') {
        if (-not (Get-Command $cmd -ErrorAction SilentlyContinue)) {
            New-Item -Path "function:global:$cmd" -Value { } | Out-Null
            $script:createdStubs += $cmd
        }
    }
}

# Target-Scoped AD Cache Keys and Group Member Cache Clearing
Describe 'Get-MtADDomainState: Target-Scoped Cache Keys' {
    It 'clears group member cache when Clear-MtADCache is invoked (global clear)' {
        InModuleScope Maester {
            $script:__MtLdapGroupMemberCache = @{'dc:group1' = @('member1')}
            Clear-MtADCache
            $script:__MtLdapGroupMemberCache.Count | Should -Be 0
        }
    }

    It 'clears group member cache when Clear-MtADCache clears the <Category> category' -ForEach @(
        @{ Category = 'Users' }
        @{ Category = 'Groups' }
    ) {
        InModuleScope Maester -Parameters @{ Category = $Category } {
            param($Category)
            $script:__MtLdapGroupMemberCache = @{'dc:group1' = @('member1')}
            Clear-MtADCache -Categories $Category
            $script:__MtLdapGroupMemberCache.Count | Should -Be 0
        }
    }

    It 'clears group member cache when Get-MtADDomainState is called with -Refresh' {
        Mock Test-MtConnection -ModuleName Maester { $true }
        Mock Connect-MtAdTarget -ModuleName Maester { throw 'Simulated connection failure' }
        InModuleScope Maester {
            $savedConnection = $__MtSession.ADConnection
            try {
                Clear-MtADCache
                $__MtSession.ADConnection = [pscustomobject]@{ ProtocolValidated = $true }
                $script:__MtLdapGroupMemberCache = @{'dc:group1' = @('member1')}
                Get-MtADDomainState -Categories Users -Refresh -ErrorAction SilentlyContinue | Out-Null
                $script:__MtLdapGroupMemberCache.Count | Should -Be 0
            }
            finally {
                $__MtSession.ADConnection = $savedConnection
            }
        }
    }

    It 'clears the whole group member cache when Clear-MtADCache is called with -ComputerName alone' {
        InModuleScope Maester {
            $script:__MtLdapGroupMemberCache = @{
                'dc01.contoso.com:CN=Domain Admins,CN=Users,DC=contoso,DC=com' = @('member1')
                'dc02.contoso.com:CN=Domain Admins,CN=Users,DC=contoso,DC=com' = @('member2')
            }
            $computerName = 'dc01.contoso.com'
            Clear-MtADCache -ComputerName $computerName
            $script:__MtLdapGroupMemberCache.Count | Should -Be 0
        }
    }

    It 'clears the whole group member cache when Clear-MtADCache clears Users with -ComputerName' {
        InModuleScope Maester {
            $script:__MtLdapGroupMemberCache = @{
                'dc01.contoso.com:CN=Domain Admins,CN=Users,DC=contoso,DC=com' = @('member1')
                'dc02.contoso.com:CN=Domain Admins,CN=Users,DC=contoso,DC=com' = @('member2')
            }
            $computerName = 'dc01.contoso.com'
            Clear-MtADCache -Categories Users -ComputerName $computerName
            $script:__MtLdapGroupMemberCache.Count | Should -Be 0
        }
    }

    It 'clears the whole group member cache when Get-MtADDomainState is called with -Refresh and -ComputerName' {
        Mock Test-MtConnection -ModuleName Maester { $true }
        Mock Connect-MtAdTarget -ModuleName Maester { throw 'Simulated connection failure' }
        InModuleScope Maester {
            $savedConnection = $__MtSession.ADConnection
            try {
                Clear-MtADCache
                $__MtSession.ADConnection = [pscustomobject]@{ ProtocolValidated = $true }
                $script:__MtLdapGroupMemberCache = @{
                    'dc01.contoso.com:CN=Domain Admins,CN=Users,DC=contoso,DC=com' = @('member1')
                    'dc02.contoso.com:CN=Domain Admins,CN=Users,DC=contoso,DC=com' = @('member2')
                }
                $computerName = 'dc01.contoso.com'
                Get-MtADDomainState -Categories Users -ComputerName $computerName -Refresh -ErrorAction SilentlyContinue | Out-Null
                $script:__MtLdapGroupMemberCache.Count | Should -Be 0
            }
            finally {
                $__MtSession.ADConnection = $savedConnection
            }
        }
    }

    It 'clears group member reads keyed by the resolved server name when -ComputerName is an alias' {
        Mock Test-MtConnection -ModuleName Maester { $true }
        Mock Connect-MtAdTarget -ModuleName Maester { throw 'Simulated connection failure' }
        InModuleScope Maester {
            $savedConnection = $__MtSession.ADConnection
            try {
                Clear-MtADCache
                $__MtSession.ADConnection = [pscustomobject]@{ ProtocolValidated = $true }
                # Get-MtLdapGroupMember keys its reads by the name the DC reports, not the name the caller passed.
                $script:__MtLdapGroupMemberCache = @{
                    'dc01.contoso.com:CN=Domain Admins,CN=Users,DC=contoso,DC=com' = @('member1')
                }
                $computerName = 'ad-test.contoso.com'
                Get-MtADDomainState -Categories Users -ComputerName $computerName -Refresh -ErrorAction SilentlyContinue | Out-Null
                $script:__MtLdapGroupMemberCache.Count | Should -Be 0
            }
            finally {
                $__MtSession.ADConnection = $savedConnection
            }
        }
    }

    It 'keeps group member cache when Get-MtADDomainState refreshes neither Users nor Groups' {
        Mock Test-MtConnection -ModuleName Maester { $true }
        Mock Connect-MtAdTarget -ModuleName Maester { throw 'Simulated connection failure' }
        InModuleScope Maester {
            $savedConnection = $__MtSession.ADConnection
            try {
                Clear-MtADCache
                $__MtSession.ADConnection = [pscustomobject]@{ ProtocolValidated = $true }
                $script:__MtLdapGroupMemberCache = @{'dc:group1' = @('member1')}
                Get-MtADDomainState -Categories Computers -Refresh -ErrorAction SilentlyContinue | Out-Null
                $script:__MtLdapGroupMemberCache.Count | Should -Be 1
            }
            finally {
                $__MtSession.ADConnection = $savedConnection
            }
        }
    }

    It 'includes target identity in metadata cache key when ResolvedDomain and ResolvedServer are set' -Skip {
        # Skipped: requires full mock environment for Get-MtADDomainState internals
    }

    It 'switching domains returns different cached data' -Skip {
        # Skipped: requires full mock environment for Get-MtADDomainState internals
    }
}

AfterAll {
    foreach ($cmd in $script:createdStubs) {
        Remove-Item -Path "function:global:$cmd" -ErrorAction SilentlyContinue
    }
}

BeforeDiscovery {
    # System.DirectoryServices.Protocols is not available on all Windows PowerShell 5.1 environments
    # (e.g. GitHub Actions windows-latest runners). Skip these tests when the assembly is missing.
    $script:HasDirectoryServicesProtocols = 'System.DirectoryServices.Protocols.LdapConnection' -as [type]
}

Describe 'Active Directory Protocol Contracts' -Skip:(-not $script:HasDirectoryServicesProtocols) {

    Describe 'Root-forest implicit credentials' {
        BeforeEach {
            InModuleScope Maester {
                $script:testLogonServer = $env:LOGONSERVER
                $env:LOGONSERVER = '\\dc01.contoso.com'
                $__MtSession.ADConnection = $null
            }

            Mock Test-MtAdProtocolPrerequisites -ModuleName Maester {
                return [PSCustomObject]@{
                    IsReady              = $true
                    AuthModes            = @('Negotiate', 'Kerberos', 'Ntlm', 'Basic')
                    TlsModes             = @('Ldaps', 'StartTls')
                    PlatformProfile      = 'WindowsPS7'
                    MissingPrerequisites = @()
                }
            }
            Mock Resolve-DnsName -ModuleName Maester {
                param($Name, $Type)
                if ($Name -eq '_ldap._tcp.dc._msdcs.contoso.com' -and $Type -eq 'SRV') {
                    return [PSCustomObject]@{
                        NameTarget = 'dc01.contoso.com.'
                        Priority   = 0
                        Weight     = 100
                        DomainName = $null
                        NameHost   = $null
                    }
                }
                throw "Unexpected DNS query: $Name"
            }
            Mock New-MtLdapConnection -ModuleName Maester {
                $id = New-Object System.DirectoryServices.Protocols.LdapDirectoryIdentifier @('localhost', 636, $false, $false)
                return New-Object System.DirectoryServices.Protocols.LdapConnection @($id)
            }
            Mock Get-MtLdapRootDse -ModuleName Maester {
                return [PSCustomObject]@{
                    DistinguishedName          = ''
                    DefaultNamingContext       = 'DC=contoso,DC=com'
                    ConfigurationNamingContext = 'CN=Configuration,DC=contoso,DC=com'
                    SchemaNamingContext        = 'CN=Schema,CN=Configuration,DC=contoso,DC=com'
                    DnsHostName                = 'dc01.contoso.com'
                    ForestFunctionality        = 7
                    DomainFunctionality        = 7
                    NamingContexts             = @('DC=contoso,DC=com', 'CN=Configuration,DC=contoso,DC=com', 'CN=Schema,CN=Configuration,DC=contoso,DC=com')
                    SupportedLdapVersion       = @(3)
                    SupportedSaslMechanisms    = @('GSSAPI', 'GSS-SPNEGO')
                }
            }
            Mock Invoke-MtLdapSearch -ModuleName Maester {
                return @(
                    [PSCustomObject]@{
                        dnsRoot     = 'contoso.com'
                        nCName      = 'DC=contoso,DC=com'
                        trustParent = $null
                    }
                )
            }
        }

        AfterEach {
            InModuleScope Maester {
                $env:LOGONSERVER = $script:testLogonServer
                $__MtSession.ADConnection = $null
            }
        }

        It 'On Windows, ambient discovery should resolve to the joined domain controller' {
            InModuleScope Maester {
                Connect-MtAdTarget
                $__MtSession.ADConnection.ResolvedServer | Should -Be 'dc01.contoso.com'
                $__MtSession.ADConnection.ResolvedDomain | Should -Be 'contoso.com'
                $__MtSession.ADConnection.ResolvedForest | Should -Be 'contoso.com'
                $__MtSession.ADConnection.AuthenticationMode | Should -Be 'Negotiate'
                $__MtSession.ADConnection.RequestedTlsMode | Should -Be 'Auto'
                $__MtSession.ADConnection.TlsMode | Should -Be 'Ldaps'

                Get-MtADDomainState -Refresh | Out-Null
                $__MtSession.ADConnection.RequestedTlsMode | Should -Be 'Auto'
                $__MtSession.ADConnection.TlsMode | Should -Be 'Ldaps'
            }
        }
    }

    Describe 'Child-domain explicit targeting' {
        BeforeEach {
            InModuleScope Maester {
                $__MtSession.ADConnection = $null
            }

            Mock Test-MtAdProtocolPrerequisites -ModuleName Maester {
                return [PSCustomObject]@{
                    IsReady              = $true
                    AuthModes            = @('Negotiate', 'Kerberos', 'Ntlm', 'Basic')
                    TlsModes             = @('Ldaps', 'StartTls')
                    PlatformProfile      = 'WindowsPS7'
                    MissingPrerequisites = @()
                }
            }
            Mock Resolve-DnsName -ModuleName Maester {
                param($Name, $Type)
                if ($Name -eq '_ldap._tcp.dc._msdcs.child.contoso.com' -and $Type -eq 'SRV') {
                    return [PSCustomObject]@{
                        NameTarget = 'dc02.child.contoso.com.'
                        Priority   = 0
                        Weight     = 100
                        DomainName = $null
                        NameHost   = $null
                    }
                }
                throw "Unexpected DNS query: $Name"
            }
            Mock New-MtLdapConnection -ModuleName Maester {
                $id = New-Object System.DirectoryServices.Protocols.LdapDirectoryIdentifier @('localhost', 636, $false, $false)
                return New-Object System.DirectoryServices.Protocols.LdapConnection @($id)
            }
            Mock Get-MtLdapRootDse -ModuleName Maester {
                return [PSCustomObject]@{
                    DistinguishedName          = ''
                    DefaultNamingContext       = 'DC=child,DC=contoso,DC=com'
                    ConfigurationNamingContext = 'CN=Configuration,DC=contoso,DC=com'
                    SchemaNamingContext        = 'CN=Schema,CN=Configuration,DC=contoso,DC=com'
                    RootDomainNamingContext    = 'DC=contoso,DC=com'
                    DnsHostName                = 'dc02.child.contoso.com'
                    ForestFunctionality        = 7
                    DomainFunctionality        = 7
                    NamingContexts             = @('DC=child,DC=contoso,DC=com', 'CN=Configuration,DC=contoso,DC=com', 'CN=Schema,CN=Configuration,DC=contoso,DC=com')
                    SupportedLdapVersion       = @(3)
                    SupportedSaslMechanisms    = @('GSSAPI', 'GSS-SPNEGO')
                }
            }
            Mock Invoke-MtLdapSearch -ModuleName Maester {
                return @(
                    [PSCustomObject]@{
                        dnsRoot     = 'child.contoso.com'
                        nCName      = 'DC=child,DC=contoso,DC=com'
                        trustParent = 'DC=contoso,DC=com'
                    },
                    [PSCustomObject]@{
                        dnsRoot     = 'contoso.com'
                        nCName      = 'DC=contoso,DC=com'
                        trustParent = $null
                    }
                )
            }
        }

        AfterEach {
            InModuleScope Maester {
                $__MtSession.ADConnection = $null
            }
        }

        It "Passing -ActiveDirectoryDomain 'child.contoso.com' should resolve to DC03" {
            InModuleScope Maester {
                Connect-MtAdTarget -ActiveDirectoryDomain 'child.contoso.com'
                $__MtSession.ADConnection.ResolvedServer | Should -Be 'dc02.child.contoso.com'
                $__MtSession.ADConnection.ResolvedDomain | Should -Be 'child.contoso.com'
                $__MtSession.ADConnection.ResolvedForest | Should -Be 'contoso.com'
            }
        }
    }

    Describe 'Separate-forest explicit targeting' {
        BeforeEach {
            InModuleScope Maester {
                $__MtSession.ADConnection = $null
            }

            Mock Test-MtAdProtocolPrerequisites -ModuleName Maester {
                return [PSCustomObject]@{
                    IsReady              = $true
                    AuthModes            = @('Negotiate', 'Kerberos', 'Ntlm', 'Basic')
                    TlsModes             = @('Ldaps', 'StartTls')
                    PlatformProfile      = 'WindowsPS7'
                    MissingPrerequisites = @()
                }
            }
            Mock Resolve-DnsName -ModuleName Maester {
                param($Name, $Type)
                if ($Name -eq '_ldap._tcp.dc._msdcs.fabrikam.com' -and $Type -eq 'SRV') {
                    return [PSCustomObject]@{
                        NameTarget = 'dc01.fabrikam.com.'
                        Priority   = 0
                        Weight     = 100
                        DomainName = $null
                        NameHost   = $null
                    }
                }
                throw "Unexpected DNS query: $Name"
            }
            Mock New-MtLdapConnection -ModuleName Maester {
                $id = New-Object System.DirectoryServices.Protocols.LdapDirectoryIdentifier @('localhost', 636, $false, $false)
                return New-Object System.DirectoryServices.Protocols.LdapConnection @($id)
            }
            Mock Get-MtLdapRootDse -ModuleName Maester {
                return [PSCustomObject]@{
                    DistinguishedName          = ''
                    DefaultNamingContext       = 'DC=fabrikam,DC=com'
                    ConfigurationNamingContext = 'CN=Configuration,DC=fabrikam,DC=com'
                    SchemaNamingContext        = 'CN=Schema,CN=Configuration,DC=fabrikam,DC=com'
                    DnsHostName                = 'dc01.fabrikam.com'
                    ForestFunctionality        = 7
                    DomainFunctionality        = 7
                    NamingContexts             = @('DC=fabrikam,DC=com', 'CN=Configuration,DC=fabrikam,DC=com', 'CN=Schema,CN=Configuration,DC=fabrikam,DC=com')
                    SupportedLdapVersion       = @(3)
                    SupportedSaslMechanisms    = @('GSSAPI', 'GSS-SPNEGO')
                }
            }
            Mock Invoke-MtLdapSearch -ModuleName Maester {
                return @(
                    [PSCustomObject]@{
                        dnsRoot     = 'fabrikam.com'
                        nCName      = 'DC=fabrikam,DC=com'
                        trustParent = $null
                    }
                )
            }
        }

        AfterEach {
            InModuleScope Maester {
                $__MtSession.ADConnection = $null
            }
        }

        It "Passing -ActiveDirectoryForest 'fabrikam.com' should resolve to DC04" {
            InModuleScope Maester {
                Connect-MtAdTarget -ActiveDirectoryForest 'fabrikam.com'
                $__MtSession.ADConnection.ResolvedServer | Should -Be 'dc01.fabrikam.com'
                $__MtSession.ADConnection.ResolvedDomain | Should -Be 'fabrikam.com'
                $__MtSession.ADConnection.ResolvedForest | Should -Be 'fabrikam.com'
            }
        }
    }

    Describe 'Basic-over-389 rejection' {
        It 'New-MtLdapConnection with -AuthType Basic -Port 389 should throw' {
            InModuleScope Maester {
                { New-MtLdapConnection -Server 'dc01.contoso.com' -Port 389 -AuthType Basic } |
                    Should -Throw -ExpectedMessage 'Basic authentication requires LDAPS on port 636 or StartTLS.'
            }
        }
    }

    Describe 'Unencrypted LDAP mode (TlsMode None)' {
        BeforeEach {
            InModuleScope Maester {
                $__MtSession.ADConnection = $null
                $__MtSession.ADCredential = $null
                $__MtSession.ADCache = @{}
            }
            Mock Test-MtAdProtocolPrerequisites -ModuleName Maester {
                [PSCustomObject]@{
                    IsReady              = $true
                    AuthModes            = @('Negotiate', 'Kerberos', 'Ntlm', 'Basic')
                    TlsModes             = @('Ldaps', 'StartTls', 'None')
                    PlatformProfile      = 'WindowsPS7'
                    MissingPrerequisites = @()
                }
            }
            Mock New-MtLdapConnection -ModuleName Maester {
                $id = New-Object System.DirectoryServices.Protocols.LdapDirectoryIdentifier @('localhost', 389, $false, $false)
                New-Object System.DirectoryServices.Protocols.LdapConnection @($id)
            }
            Mock Get-MtLdapRootDse -ModuleName Maester {
                [PSCustomObject]@{
                    DefaultNamingContext       = 'DC=contoso,DC=com'
                    RootDomainNamingContext    = 'DC=contoso,DC=com'
                    ConfigurationNamingContext = 'CN=Configuration,DC=contoso,DC=com'
                    SchemaNamingContext        = 'CN=Schema,CN=Configuration,DC=contoso,DC=com'
                    DnsHostName                = 'dc01.contoso.com'
                }
            }
            Mock Invoke-MtLdapSearch -ModuleName Maester {
                [PSCustomObject]@{ dnsRoot = 'contoso.com'; nCName = 'DC=contoso,DC=com'; trustParent = $null }
            }
            Mock Write-Warning -ModuleName Maester { }
        }

        AfterEach {
            InModuleScope Maester {
                $__MtSession.ADConnection = $null
                $__MtSession.ADCredential = $null
                $__MtSession.ADCache = @{}
            }
        }

        It 'Connect-MtAdTarget with -TlsMode None without -ForceUnencrypted should throw' {
            InModuleScope Maester {
                { Connect-MtAdTarget -ActiveDirectoryServer 'dc01.contoso.com' -TlsMode 'None' -AuthMode 'Negotiate' } |
                    Should -Throw -ExpectedMessage "*TLS mode 'None' requires -ForceUnencrypted.*"
                Should -Invoke New-MtLdapConnection -Times 0 -Exactly
            }
        }

        It 'Connect-MtAdTarget with -TlsMode None and -ForceUnencrypted should succeed' {
            InModuleScope Maester {
                Connect-MtAdTarget -ActiveDirectoryServer 'dc01.contoso.com' -TlsMode 'None' -AuthMode 'Negotiate' -ForceUnencrypted
                $__MtSession.ADConnection.TlsMode | Should -Be 'None'
                $__MtSession.ADConnection.ForceUnencrypted | Should -BeTrue
                Should -Invoke New-MtLdapConnection -Times 1 -Exactly -ParameterFilter { $Port -eq 389 -and -not $UseStartTls }
            }
        }

        It 'Connect-MtAdTarget with -TlsMode None and -AuthMode Basic should throw' {
            InModuleScope Maester {
                $cred = [PSCredential]::new('CONTOSO\user', (ConvertTo-SecureString 'pass' -AsPlainText -Force))
                { Connect-MtAdTarget -ActiveDirectoryServer 'dc01.contoso.com' -TlsMode 'None' -AuthMode 'Basic' -ForceUnencrypted -ActiveDirectoryCredential $cred } |
                    Should -Throw -ExpectedMessage '*Basic authentication without TLS requires the additional -AllowPlaintextPassword acknowledgement*'
                Should -Invoke New-MtLdapConnection -Times 0 -Exactly
            }
        }

        It 'New-MtAdProtocolConnection with TlsMode None uses port 389 without StartTLS' {
            InModuleScope Maester {
                $evidence = [PSCustomObject]@{
                    ResolvedServer       = 'dc01.contoso.com'
                    AuthenticationMode   = 'Negotiate'
                    TlsMode              = 'None'
                    ForceUnencrypted     = $true
                    SkipCertificateCheck = $false
                }

                $connection = New-MtAdProtocolConnection -ProtocolEvidence $evidence
                $connection.Dispose()
                Should -Invoke New-MtLdapConnection -Times 1 -Exactly -ParameterFilter { $Port -eq 389 -and -not $UseStartTls }
            }
        }

        It 'Preserves the opt-in for domain-state re-probes and reads' {
            InModuleScope Maester {
                Mock Get-MtLdapDomain { [PSCustomObject]@{ Name = 'contoso.com' } }
                Connect-MtAdTarget -ActiveDirectoryServer 'dc01.contoso.com' -TlsMode None -ForceUnencrypted
                $state = Get-MtADDomainState -Categories Domain -Refresh -ErrorAction Stop
                $state.Domain.Name | Should -Be 'contoso.com'
                $state.ProtocolEvidence.TlsMode | Should -Be 'None'
                $__MtSession.ADConnection.ForceUnencrypted | Should -BeTrue
                Should -Invoke New-MtLdapConnection -Times 3 -Exactly -ParameterFilter { $Port -eq 389 -and -not $UseStartTls }
            }
        }

        It 'Preserves the opt-in for Group Policy re-probes and reads' {
            InModuleScope Maester {
                Mock Get-MtLdapGpo { @() }
                Mock Get-MtLdapGpoLink { @() }
                Connect-MtAdTarget -ActiveDirectoryServer 'dc01.contoso.com' -TlsMode None -ForceUnencrypted
                Get-MtADGpoState -Refresh -ErrorAction Stop | Should -Not -BeNullOrEmpty
                Should -Invoke New-MtLdapConnection -Times 3 -Exactly -ParameterFilter { $Port -eq 389 -and -not $UseStartTls }
            }
        }

        It 'Preserves the opt-in for DACL re-probes and reads' -Skip:(-not $IsWindows) {
            InModuleScope Maester {
                Mock Get-MtLdapDacl { [PSCustomObject]@{ DistinguishedName = 'DC=contoso,DC=com' } }
                Connect-MtAdTarget -ActiveDirectoryServer 'dc01.contoso.com' -TlsMode None -ForceUnencrypted
                Get-MtADDacls -Refresh -ErrorAction Stop | Should -Not -BeNullOrEmpty
                Should -Invoke New-MtLdapConnection -Times 3 -Exactly -ParameterFilter { $Port -eq 389 -and -not $UseStartTls }
            }
        }

        It 'Forwards the public opt-in and TLS mode' {
            Connect-Maester -Service ActiveDirectory -ActiveDirectoryServer 'dc01.contoso.com' -ActiveDirectoryTlsMode None -ActiveDirectoryForceUnencrypted
            InModuleScope Maester {
                $__MtSession.ADConnection.Connected | Should -BeTrue
                $__MtSession.ADConnection.ForceUnencrypted | Should -BeTrue
                $__MtSession.ADConnection.TlsMode | Should -Be 'None'
            }
        }

        It 'Keeps the public default encrypted without an opt-in' {
            Connect-Maester -Service ActiveDirectory -ActiveDirectoryServer 'dc01.contoso.com'
            InModuleScope Maester {
                $__MtSession.ADConnection.ForceUnencrypted | Should -BeFalse
                $__MtSession.ADConnection.TlsMode | Should -Be 'Ldaps'
            }
            Should -Invoke Write-Warning -ModuleName Maester -Times 0 -Exactly
        }

        It 'Preserves <Protection> opt-ins through the public connection and <Collector> reads' -ForEach @(
            @{ Protection = 'unsigned'; Collector = 'domain' }
            @{ Protection = 'unsigned'; Collector = 'gpo' }
            @{ Protection = 'plaintext-password'; Collector = 'domain' }
            @{ Protection = 'plaintext-password'; Collector = 'gpo' }
        ) {
            InModuleScope Maester -Parameters @{ Protection = $Protection; Collector = $Collector } {
                param($Protection, $Collector)
                Mock Get-MtLdapDomain { [PSCustomObject]@{ Name = 'contoso.com' } }
                Mock Get-MtLdapGpo { @() }
                Mock Get-MtLdapGpoLink { @() }
                $parameters = @{ Service = 'ActiveDirectory'; ActiveDirectoryServer = 'dc01.contoso.com'; ActiveDirectoryTlsMode = 'None'; ActiveDirectoryForceUnencrypted = $true }
                if ($Protection -eq 'unsigned') {
                    $parameters.ActiveDirectoryForceUnsigned = $true
                } else {
                    $parameters.ActiveDirectoryAuthMode = 'Basic'
                    $parameters.ActiveDirectoryAllowPlaintextPassword = $true
                    $parameters.ActiveDirectoryCredential = [PSCredential]::new('fixture', (ConvertTo-SecureString 'fake' -AsPlainText -Force))
                }
                Connect-Maester @parameters
                if ($Collector -eq 'domain') {
                    $state = Get-MtADDomainState -Categories Domain -Refresh -ErrorAction Stop
                    $state.ProtocolEvidence.ForceUnsigned | Should -Be ($Protection -eq 'unsigned')
                    $state.ProtocolEvidence.AllowPlaintextPassword | Should -Be ($Protection -eq 'plaintext-password')
                } else {
                    Get-MtADGpoState -Refresh -ErrorAction Stop | Should -Not -BeNullOrEmpty
                }
                Should -Invoke New-MtLdapConnection -Times 3 -Exactly -ParameterFilter {
                    $Port -eq 389 -and $ForceUnencrypted -and
                    ([bool]$ForceUnsigned -eq ($Protection -eq 'unsigned')) -and
                    ([bool]$AllowPlaintextPassword -eq ($Protection -eq 'plaintext-password'))
                }
            }
        }

        It 'Preserves <Protection> opt-ins through DACL reads' -Skip:(-not $IsWindows) -ForEach @(
            @{ Protection = 'unsigned' }
            @{ Protection = 'plaintext-password' }
        ) {
            InModuleScope Maester -Parameters @{ Protection = $Protection } {
                param($Protection)
                Mock Get-MtLdapDacl { [PSCustomObject]@{ DistinguishedName = 'DC=contoso,DC=com' } }
                $parameters = @{ ActiveDirectoryServer = 'dc01.contoso.com'; TlsMode = 'None'; ForceUnencrypted = $true }
                if ($Protection -eq 'unsigned') {
                    $parameters.ForceUnsigned = $true
                } else {
                    $parameters.AuthMode = 'Basic'
                    $parameters.AllowPlaintextPassword = $true
                    $parameters.ActiveDirectoryCredential = [PSCredential]::new('fixture', (ConvertTo-SecureString 'fake' -AsPlainText -Force))
                }
                Connect-MtAdTarget @parameters
                Get-MtADDacls -Refresh -ErrorAction Stop | Should -Not -BeNullOrEmpty
                Should -Invoke New-MtLdapConnection -Times 3 -Exactly -ParameterFilter {
                    $Port -eq 389 -and $ForceUnencrypted -and
                    ([bool]$ForceUnsigned -eq ($Protection -eq 'unsigned')) -and
                    ([bool]$AllowPlaintextPassword -eq ($Protection -eq 'plaintext-password'))
                }
            }
        }

        It 'Rejects incompatible opt-ins before creating a connection' {
            InModuleScope Maester {
                { Connect-MtAdTarget -ActiveDirectoryServer 'dc01.contoso.com' -ForceUnsigned } | Should -Throw '*ForceUnsigned requires*'
                { Connect-MtAdTarget -ActiveDirectoryServer 'dc01.contoso.com' -TlsMode None -ForceUnencrypted -AllowPlaintextPassword } | Should -Throw '*AllowPlaintextPassword requires*'
                { Connect-MtAdTarget -ActiveDirectoryDomain 'contoso.com' -TlsMode None -ForceUnencrypted -AuthMode Basic -AllowPlaintextPassword } | Should -Throw '*requires an explicit -ActiveDirectoryServer*'
                Should -Invoke New-MtLdapConnection -Times 0 -Exactly
            }
        }

        It '<Mode> never falls back to LDAP without TLS, even with the force switch' -ForEach @(
            @{ Mode = 'Auto'; Attempts = 2 }
            @{ Mode = 'Ldaps'; Attempts = 1 }
            @{ Mode = 'StartTls'; Attempts = 1 }
        ) {
            InModuleScope Maester -Parameters @{ Mode = $Mode; Attempts = $Attempts } {
                param($Mode, $Attempts)
                Mock New-MtLdapConnection { throw 'TLS failed' }
                $connectParameters = @{
                    ActiveDirectoryServer = 'dc01.contoso.com'
                    TlsMode               = $Mode
                    ForceUnencrypted      = $true
                }
                { Connect-MtAdTarget @connectParameters } | Should -Throw
                Should -Invoke New-MtLdapConnection -Times $Attempts -Exactly
                Should -Invoke New-MtLdapConnection -Times 0 -Exactly -ParameterFilter { $Port -eq 389 -and -not $UseStartTls }
                Should -Invoke Write-Warning -Times 0 -Exactly
            }
        }
    }

    Describe 'Basic-over-LDAPS success path' {
        BeforeEach {
            $script:bindCalled = $false
            Mock New-Object -ModuleName Maester {
                param($TypeName, $ArgumentList)

                switch ($TypeName) {
                    'System.DirectoryServices.Protocols.LdapDirectoryIdentifier' {
                        return [PSCustomObject]@{ Servers = @($ArgumentList[0]); PortNumber = $ArgumentList[1] }
                    }
                    'System.DirectoryServices.Protocols.LdapConnection' {
                        $fakeSessionOptions = [PSCustomObject]@{
                            ProtocolVersion   = 3
                            ReferralChasing   = 'All'
                            SecureSocketLayer = $false
                        } | Add-Member -MemberType ScriptMethod -Name 'StartTransportLayerSecurity' -Value {
                            param($controls)
                            [void]$controls
                        } -PassThru

                        $conn = [PSCustomObject]@{
                            AuthType       = 'Negotiate'
                            Timeout        = [timespan]::FromSeconds(30)
                            SessionOptions = $fakeSessionOptions
                            Credential     = $null
                        } | Add-Member -MemberType ScriptMethod -Name 'Bind' -Value { $script:bindCalled = $true } -PassThru |
                           Add-Member -MemberType ScriptMethod -Name 'Dispose' -Value {} -PassThru
                        return $conn
                    }
                }

                & (Get-Command New-Object -CommandType Cmdlet) @PSBoundParameters
            }
        }

        It 'New-MtLdapConnection with -AuthType Basic -Port 636 should succeed' {
            InModuleScope Maester {
                $cred = [PSCredential]::new('CONTOSO\Maester', (ConvertTo-SecureString 'not-a-real-password' -AsPlainText -Force))
                $connection = New-MtLdapConnection -Server 'dc01.contoso.com' -Port 636 -AuthType Basic -Credential $cred
                $connection.SessionOptions.SecureSocketLayer | Should -BeTrue
                $connection.SessionOptions.ReferralChasing | Should -Be ([System.DirectoryServices.Protocols.ReferralChasingOptions]::None)
            }
        }

        It 'New-MtLdapConnection with -AuthType Basic should convert DNS domain format to UPN' {
            InModuleScope Maester {
                $cred = [PSCredential]::new('contoso.com\Maester', (ConvertTo-SecureString 'not-a-real-password' -AsPlainText -Force))
                $connection = New-MtLdapConnection -Server 'dc01.contoso.com' -Port 636 -AuthType Basic -Credential $cred
                # .NET Framework (PS 5.1) parses UPN into UserName + Domain; .NET Core keeps the full UPN in UserName.
                # Both are valid for Basic auth, so accept either representation.
                $validUserNameFormats = @('Maester@contoso.com', 'Maester')
                $connection.Credential.UserName | Should -BeIn $validUserNameFormats
                if ($connection.Credential.UserName -eq 'Maester') {
                    $connection.Credential.Domain | Should -Be 'contoso.com'
                }
                else {
                    $connection.Credential.Domain | Should -BeNullOrEmpty
                }
            }
        }
    }

    Describe 'StartTLS negotiation invocation' {
        BeforeEach {
            $script:startTlsCalled = $false
            Mock New-Object -ModuleName Maester {
                param($TypeName, $ArgumentList)

                switch ($TypeName) {
                    'System.DirectoryServices.Protocols.LdapDirectoryIdentifier' {
                        return [PSCustomObject]@{ Servers = @($ArgumentList[0]); PortNumber = $ArgumentList[1] }
                    }
                    'System.DirectoryServices.Protocols.LdapConnection' {
                        $fakeSessionOptions = [PSCustomObject]@{
                            ProtocolVersion   = 3
                            ReferralChasing   = 'All'
                            SecureSocketLayer = $false
                        } | Add-Member -MemberType ScriptMethod -Name 'StartTransportLayerSecurity' -Value {
                            param($controls)
                            [void]$controls
                            $script:startTlsCalled = $true
                        } -PassThru

                        $conn = [PSCustomObject]@{
                            AuthType       = 'Negotiate'
                            Timeout        = [timespan]::FromSeconds(30)
                            SessionOptions = $fakeSessionOptions
                            Credential     = $null
                        } | Add-Member -MemberType ScriptMethod -Name 'Bind' -Value {} -PassThru |
                           Add-Member -MemberType ScriptMethod -Name 'Dispose' -Value {} -PassThru
                        return $conn
                    }
                    'System.DirectoryServices.Protocols.DirectoryControlCollection' {
                        return [PSCustomObject]@{}
                    }
                }

                & (Get-Command New-Object -CommandType Cmdlet) @PSBoundParameters
            }
        }

        It 'New-MtLdapConnection with -UseStartTls -Port 389 should call StartTransportLayerSecurity' {
            InModuleScope Maester {
                { New-MtLdapConnection -Server 'dc01.contoso.com' -Port 389 -UseStartTls -AuthType Basic -Credential (
                    [PSCredential]::new('user', (ConvertTo-SecureString 'pass' -AsPlainText -Force))
                ) } | Should -Not -Throw
            }
            $script:startTlsCalled | Should -BeTrue
        }
    }

    Describe 'TLS-resolved re-probe uses StartTLS port' {
        BeforeEach {
            InModuleScope Maester {
                $__MtSession.ADConnection = $null
                $script:PortsUsed = [System.Collections.Generic.List[object]]::new()
            }

            # Avoid ambient AD discovery by mocking the initial connect
            Mock Connect-MtAdTarget -ModuleName Maester {
                return [PSCustomObject]@{}
            }

            Mock Test-MtAdProtocolPrerequisites -ModuleName Maester {
                return [PSCustomObject]@{
                    IsReady              = $true
                    AuthModes            = @('Negotiate', 'Kerberos', 'Ntlm', 'Basic')
                    TlsModes             = @('Ldaps', 'StartTls')
                    PlatformProfile      = 'WindowsPS7'
                    MissingPrerequisites = @()
                }
            }
            Mock New-MtLdapConnection -ModuleName Maester {
                param($Server, $Port, $AuthType, [PSCredential]$Credential, $UseStartTls)
                # Be robust to parameter naming differences in mock binding (Port vs PortNumber)
                $portValue = if ($PSBoundParameters.ContainsKey('Port')) { $Port } elseif ($PSBoundParameters.ContainsKey('PortNumber')) { $PSBoundParameters['PortNumber'] } else { $Port }
                if (-not $script:PortsUsed) {
                    $script:PortsUsed = [System.Collections.Generic.List[object]]::new()
                }
                $script:PortsUsed.Add($portValue)
                return [pscustomobject]@{ Port = $portValue }
            }
            Mock Get-MtLdapRootDse -ModuleName Maester {
                return [PSCustomObject]@{
                    DistinguishedName          = ''
                    DefaultNamingContext       = 'DC=contoso,DC=com'
                    ConfigurationNamingContext = 'CN=Configuration,DC=contoso,DC=com'
                    SchemaNamingContext        = 'CN=Schema,CN=Configuration,DC=contoso,DC=com'
                    DnsHostName                = 'dc01.contoso.com'
                    ForestFunctionality        = 7
                    DomainFunctionality        = 7
                    NamingContexts             = @('DC=contoso,DC=com', 'CN=Configuration,DC=contoso,DC=com', 'CN=Schema,CN=Configuration,DC=contoso,DC=com')
                    SupportedLdapVersion       = @(3)
                    SupportedSaslMechanisms    = @('GSSAPI', 'GSS-SPNEGO')
                }
            }
            Mock Invoke-MtLdapSearch -ModuleName Maester {
                return @(
                    [PSCustomObject]@{
                        dnsRoot     = 'contoso.com'
                        nCName      = 'DC=contoso,DC=com'
                        trustParent = $null
                    }
                )
            }
        }

        AfterEach {
            InModuleScope Maester {
                $__MtSession.ADConnection = $null
            }
        }

        It 'Re-probe with resolved TLS mode uses StartTLS port (389) on -Refresh' -Skip {
            InModuleScope Maester {
                # Initial connection with -TlsMode Auto (implicitly resolved to LDAPS or StartTLS by mocks)
                Connect-MtAdTarget

                # Replace the ADConnection object with a prepared one that has a resolved TLS mode
                $__MtSession.ADConnection = [PSCustomObject]@{
                    RequestedAuthMode = 'Negotiate'
                    TlsMode           = 'StartTls'
                }

                # Clear any previously captured ports to focus on the re-probe path
                $script:PortsUsed = [System.Collections.Generic.List[object]]::new()

                # Trigger re-probe
                Get-MtADDomainState -Refresh | Out-Null

                # Expect that the re-probe used port 389 (StartTLS), not 636 (LDAPS)
                $script:PortsUsed | Should -Contain 389
                $script:PortsUsed | Should -Not -Contain 636
            }
        }
    }

    Describe 'TLS fallback order' {
        BeforeEach {
            InModuleScope Maester {
                $__MtSession.ADConnection = $null
            }

            $script:connectionCalls = [System.Collections.Generic.List[object]]::new()

            Mock Test-MtAdProtocolPrerequisites -ModuleName Maester {
                return [PSCustomObject]@{
                    IsReady              = $true
                    AuthModes            = @('Negotiate', 'Kerberos', 'Ntlm', 'Basic')
                    TlsModes             = @('Ldaps', 'StartTls')
                    PlatformProfile      = 'WindowsPS7'
                    MissingPrerequisites = @()
                }
            }
            Mock Resolve-DnsName -ModuleName Maester {
                param($Name, $Type)
                if ($Name -eq '_ldap._tcp.dc._msdcs.contoso.com' -and $Type -eq 'SRV') {
                    return [PSCustomObject]@{
                        NameTarget = 'dc01.contoso.com.'
                        Priority   = 0
                        Weight     = 100
                    }
                }
                throw "Unexpected DNS query: $Name"
            }
            Mock New-MtLdapConnection -ModuleName Maester {
                param($Server, $Port, $UseStartTls)
                $script:connectionCalls.Add([PSCustomObject]@{
                    Server      = $Server
                    Port        = $Port
                    UseStartTls = [bool]$UseStartTls
                }) | Out-Null
                if ($Port -eq 636) {
                    throw 'Connection refused on port 636'
                }
                $id = New-Object System.DirectoryServices.Protocols.LdapDirectoryIdentifier @('localhost', $Port, $false, $false)
                return New-Object System.DirectoryServices.Protocols.LdapConnection @($id)
            }
            Mock Get-MtLdapRootDse -ModuleName Maester {
                return [PSCustomObject]@{
                    DistinguishedName          = ''
                    DefaultNamingContext       = 'DC=contoso,DC=com'
                    ConfigurationNamingContext = 'CN=Configuration,DC=contoso,DC=com'
                    SchemaNamingContext        = 'CN=Schema,CN=Configuration,DC=contoso,DC=com'
                    DnsHostName                = 'dc01.contoso.com'
                    ForestFunctionality        = 7
                    DomainFunctionality        = 7
                    NamingContexts             = @('DC=contoso,DC=com', 'CN=Configuration,DC=contoso,DC=com', 'CN=Schema,CN=Configuration,DC=contoso,DC=com')
                    SupportedLdapVersion       = @(3)
                    SupportedSaslMechanisms    = @('GSSAPI', 'GSS-SPNEGO')
                }
            }
            Mock Invoke-MtLdapSearch -ModuleName Maester {
                return @(
                    [PSCustomObject]@{
                        dnsRoot     = 'contoso.com'
                        nCName      = 'DC=contoso,DC=com'
                        trustParent = $null
                    }
                )
            }
        }

        AfterEach {
            InModuleScope Maester {
                $__MtSession.ADConnection = $null
            }
        }

        It 'Connect-MtAdTarget should try LDAPS (636) first, then StartTLS (389)' {
            InModuleScope Maester {
                Connect-MtAdTarget -ActiveDirectoryDomain 'contoso.com' -TlsMode Auto
                $__MtSession.ADConnection.TlsMode | Should -Be 'StartTls'
            }
            $script:connectionCalls.Count | Should -Be 2
            $script:connectionCalls[0].Port | Should -Be 636
            $script:connectionCalls[0].UseStartTls | Should -BeFalse
            $script:connectionCalls[1].Port | Should -Be 389
            $script:connectionCalls[1].UseStartTls | Should -BeTrue
        }

        # Enhanced error message when both TLS modes fail
        It 'Enhanced error message when both TLS modes fail' {
            # Override the base mock so both TLS paths fail
            Mock -ModuleName Maester -CommandName New-MtLdapConnection -MockWith {
                param($Port)
                $script:connectionCalls.Add([PSCustomObject]@{ Port = $Port })
                throw [System.Exception]::new("Port $Port failed")
            }

            { InModuleScope Maester { Connect-MtAdTarget -ActiveDirectoryDomain 'contoso.com' -TlsMode Auto } } | Should -Throw '*Could not establish an LDAP connection*'
            $script:connectionCalls.Count | Should -Be 2
            $script:connectionCalls[0].Port | Should -Be 636
            $script:connectionCalls[1].Port | Should -Be 389
        }

        It 'Original exception preserved when only one TLS mode fails' {
            Mock -ModuleName Maester -CommandName New-MtLdapConnection -ParameterFilter { param($Port) $Port -eq 636 } -MockWith {
                throw [System.Exception]::new('Port 636 failed')
            }
            Mock -ModuleName Maester -CommandName New-MtLdapConnection -ParameterFilter { param($Port) $Port -eq 389 } -MockWith {
                return [PSCustomObject]@{ }
            }

            { InModuleScope Maester { Connect-MtAdTarget -ActiveDirectoryDomain 'contoso.com' -TlsMode Ldaps } } | Should -Throw
            $script:connectionCalls.Count | Should -Be 1
            $script:connectionCalls[0].Port | Should -Be 636
        }
    }

    Describe 'Platform-aware TLS fallback on non-Windows' {
        BeforeEach {
            InModuleScope Maester {
                $__MtSession.ADConnection = $null
            }

            Mock Test-MtAdProtocolPrerequisites -ModuleName Maester {
                return [PSCustomObject]@{
                    IsReady              = $true
                    AuthModes            = @('Negotiate', 'Kerberos', 'Basic')
                    TlsModes             = @('Ldaps', 'StartTls')
                    PlatformProfile      = 'LinuxPS7'
                    MissingPrerequisites = @()
                }
            }
            Mock New-MtLdapConnection -ModuleName Maester {
                param($Port)
                throw "Connection refused on port $Port"
            }
            Mock Get-MtLdapRootDse -ModuleName Maester {
                throw 'Should not be called'
            }
        }

        It 'Auto mode on Linux skips StartTLS and only attempts LDAPS' {
            InModuleScope Maester {
                $cred = New-Object System.Management.Automation.PSCredential ('user@contoso.com', (ConvertTo-SecureString 'password' -AsPlainText -Force))

                $thrownError = { Connect-MtAdTarget -ActiveDirectoryServer 'dc01.contoso.com' -ActiveDirectoryCredential $cred -TlsMode Auto } | Should -Throw -PassThru
                $thrownError.Exception.Message | Should -Not -Match 'StartTLS'
            }

            Should -Invoke New-MtLdapConnection -ModuleName Maester -Times 1 -ParameterFilter { $Port -eq 636 }
            Should -Invoke New-MtLdapConnection -ModuleName Maester -Times 0 -ParameterFilter { $Port -eq 389 }
        }

        It 'Auto mode on Linux logs LDAPS-only certificate guidance when LDAPS fails with cert error' {
            InModuleScope Maester {
                $cred = New-Object System.Management.Automation.PSCredential ('user@contoso.com', (ConvertTo-SecureString 'password' -AsPlainText -Force))

                Mock New-MtLdapConnection -ModuleName Maester {
                    throw 'The remote certificate is invalid according to the validation procedure.'
                }

                $verboseOutput = [System.Collections.Generic.List[object]]::new()
                $thrownError = $null
                try {
                    Connect-MtAdTarget -ActiveDirectoryServer 'dc01.contoso.com' -ActiveDirectoryCredential $cred -TlsMode Auto -Verbose 4>&1 | ForEach-Object { $verboseOutput.Add($_) }
                }
                catch {
                    $thrownError = $_
                }

                $thrownError | Should -Not -BeNullOrEmpty
                $thrownError.Exception.Message | Should -Not -Match 'StartTLS'

                $verboseText = ($verboseOutput | Where-Object { $null -ne $_ } | ForEach-Object { $_.ToString() }) -join ' '
                $verboseText | Should -Match 'LDAPS connection failed due to certificate issues'
                $verboseText | Should -Not -Match 'Both LDAPS and StartTLS failed'
            }
        }

        It 'explicit StartTls on Linux still attempts StartTLS' {
            InModuleScope Maester {
                $cred = New-Object System.Management.Automation.PSCredential ('user@contoso.com', (ConvertTo-SecureString 'password' -AsPlainText -Force))

                Mock New-MtLdapConnection -ModuleName Maester {
                    param($Port, $UseStartTls)
                    if ($Port -eq 389 -and $UseStartTls) {
                        $id = New-Object System.DirectoryServices.Protocols.LdapDirectoryIdentifier @('localhost', 389, $false, $false)
                        return New-Object System.DirectoryServices.Protocols.LdapConnection @($id)
                    }
                    throw 'Connection refused'
                }
                Mock Get-MtLdapRootDse -ModuleName Maester {
                    return [PSCustomObject]@{
                        DistinguishedName          = ''
                        DefaultNamingContext       = 'DC=contoso,DC=com'
                        ConfigurationNamingContext = 'CN=Configuration,DC=contoso,DC=com'
                        SchemaNamingContext        = 'CN=Schema,CN=Configuration,DC=contoso,DC=com'
                        DnsHostName                = 'dc01.contoso.com'
                        ForestFunctionality        = 7
                        DomainFunctionality        = 7
                        NamingContexts             = @('DC=contoso,DC=com', 'CN=Configuration,DC=contoso,DC=com', 'CN=Schema,CN=Configuration,DC=contoso,DC=com')
                        SupportedLdapVersion       = @(3)
                        SupportedSaslMechanisms    = @('GSSAPI', 'GSS-SPNEGO')
                    }
                }
                Mock Invoke-MtLdapSearch -ModuleName Maester {
                    return @(
                        [PSCustomObject]@{
                            dnsRoot     = 'contoso.com'
                            nCName      = 'DC=contoso,DC=com'
                            trustParent = $null
                        }
                    )
                }

                $result = Connect-MtAdTarget -ActiveDirectoryServer 'dc01.contoso.com' -ActiveDirectoryCredential $cred -TlsMode StartTls -PassThru

                $result.TlsMode | Should -Be 'StartTls'
            }

            Should -Invoke New-MtLdapConnection -ModuleName Maester -Times 1 -ParameterFilter { $Port -eq 389 -and $UseStartTls -eq $true }
        }
    }

    Describe 'Certificate error detection and guidance' {
        BeforeEach {
            InModuleScope Maester {
                $__MtSession.ADConnection = $null
            }

            Mock Test-MtAdProtocolPrerequisites -ModuleName Maester {
                return [PSCustomObject]@{
                    IsReady              = $true
                    AuthModes            = @('Negotiate', 'Kerberos', 'Ntlm', 'Basic')
                    TlsModes             = @('Ldaps', 'StartTls')
                    PlatformProfile      = 'WindowsPS7'
                    MissingPrerequisites = @()
                }
            }
        }

        It 'logs certificate guidance when LDAPS fails with cert error and StartTLS succeeds' {
            InModuleScope Maester {
                $cred = New-Object System.Management.Automation.PSCredential ('user@contoso.com', (ConvertTo-SecureString 'password' -AsPlainText -Force))

                Mock New-MtLdapConnection -ModuleName Maester {
                    param($Port, $UseStartTls)
                    if ($Port -eq 636) {
                        throw 'The remote certificate is invalid according to the validation procedure.'
                    }
                    if ($Port -eq 389 -and $UseStartTls) {
                        $id = New-Object System.DirectoryServices.Protocols.LdapDirectoryIdentifier @('localhost', 389, $false, $false)
                        return New-Object System.DirectoryServices.Protocols.LdapConnection @($id)
                    }
                    throw 'Connection refused'
                }
                Mock Get-MtLdapRootDse -ModuleName Maester {
                    return [PSCustomObject]@{
                        DistinguishedName          = ''
                        DefaultNamingContext       = 'DC=contoso,DC=com'
                        ConfigurationNamingContext = 'CN=Configuration,DC=contoso,DC=com'
                        SchemaNamingContext        = 'CN=Schema,CN=Configuration,DC=contoso,DC=com'
                        DnsHostName                = 'dc01.contoso.com'
                        ForestFunctionality        = 7
                        DomainFunctionality        = 7
                        NamingContexts             = @('DC=contoso,DC=com', 'CN=Configuration,DC=contoso,DC=com', 'CN=Schema,CN=Configuration,DC=contoso,DC=com')
                        SupportedLdapVersion       = @(3)
                        SupportedSaslMechanisms    = @('GSSAPI', 'GSS-SPNEGO')
                    }
                }
                Mock Invoke-MtLdapSearch -ModuleName Maester {
                    return @(
                        [PSCustomObject]@{
                            dnsRoot     = 'contoso.com'
                            nCName      = 'DC=contoso,DC=com'
                            trustParent = $null
                        }
                    )
                }

                $verboseOutput = Connect-MtAdTarget -ActiveDirectoryServer 'dc01.contoso.com' -ActiveDirectoryCredential $cred -TlsMode Auto -Verbose 4>&1

                $verboseStrings = $verboseOutput | ForEach-Object { $_.ToString() }
                ($verboseStrings -join ' ') | Should -Match 'LDAPS connection failed due to certificate validation'
                ($verboseStrings -join ' ') | Should -Match 'Attempting StartTLS fallback on port 389'
                ($verboseStrings -join ' ') | Should -Match 'StartTLS fallback succeeded. Connected using TLS on port 389. Note: The DC LDAPS certificate \(port 636\) is misconfigured.'
            }
        }

        It 'logs both-fail certificate guidance when both TLS modes fail with cert errors' {
            InModuleScope Maester {
                $cred = New-Object System.Management.Automation.PSCredential ('user@contoso.com', (ConvertTo-SecureString 'password' -AsPlainText -Force))

                Mock New-MtLdapConnection -ModuleName Maester {
                    throw 'The remote certificate is invalid according to the validation procedure.'
                }
                Mock Get-MtLdapRootDse -ModuleName Maester {
                    throw 'Should not be called'
                }

                $verboseOutput = [System.Collections.Generic.List[object]]::new()
                $thrownError = $null
                try {
                    Connect-MtAdTarget -ActiveDirectoryServer 'dc01.contoso.com' -ActiveDirectoryCredential $cred -TlsMode Auto -Verbose 4>&1 | ForEach-Object { $verboseOutput.Add($_) }
                }
                catch {
                    $thrownError = $_
                }

                $thrownError | Should -Not -BeNullOrEmpty
                $thrownError.Exception.Message | Should -Match 'certificate|Check that the DC certificate'

                $verboseStrings = $verboseOutput | Where-Object { $null -ne $_ } | ForEach-Object { $_.ToString() }
                ($verboseStrings -join ' ') | Should -Match 'Both LDAPS and StartTLS failed due to certificate issues'
            }
        }
    }

    Describe 'Selector mismatch' {
        BeforeEach {
            InModuleScope Maester {
                $__MtSession.ADConnection = $null
            }

            Mock Test-MtAdProtocolPrerequisites -ModuleName Maester {
                return [PSCustomObject]@{
                    IsReady              = $true
                    AuthModes            = @('Negotiate', 'Kerberos', 'Ntlm', 'Basic')
                    TlsModes             = @('Ldaps', 'StartTls')
                    PlatformProfile      = 'WindowsPS7'
                    MissingPrerequisites = @()
                }
            }
            Mock New-MtLdapConnection -ModuleName Maester {
                $id = New-Object System.DirectoryServices.Protocols.LdapDirectoryIdentifier @('localhost', 636, $false, $false)
                return New-Object System.DirectoryServices.Protocols.LdapConnection @($id)
            }
            Mock Get-MtLdapRootDse -ModuleName Maester {
                return [PSCustomObject]@{
                    DistinguishedName          = ''
                    DefaultNamingContext       = 'DC=other,DC=domain,DC=com'
                    ConfigurationNamingContext = 'CN=Configuration,DC=other,DC=domain,DC=com'
                    SchemaNamingContext        = 'CN=Schema,CN=Configuration,DC=other,DC=domain,DC=com'
                    DnsHostName                = 'dc01.other.domain.com'
                    ForestFunctionality        = 7
                    DomainFunctionality        = 7
                    NamingContexts             = @('DC=other,DC=domain,DC=com', 'CN=Configuration,DC=other,DC=domain,DC=com', 'CN=Schema,CN=Configuration,DC=other,DC=domain,DC=com')
                    SupportedLdapVersion       = @(3)
                    SupportedSaslMechanisms    = @('GSSAPI', 'GSS-SPNEGO')
                }
            }
            Mock Invoke-MtLdapSearch -ModuleName Maester {
                return @(
                    [PSCustomObject]@{
                        dnsRoot     = 'other.domain.com'
                        nCName      = 'DC=other,DC=domain,DC=com'
                        trustParent = $null
                    }
                )
            }
        }

        AfterEach {
            InModuleScope Maester {
                $__MtSession.ADConnection = $null
            }
        }

        It 'Passing conflicting selectors should throw' {
            InModuleScope Maester {
                { Connect-MtAdTarget -ActiveDirectoryServer 'dc01.contoso.com' -ActiveDirectoryDomain 'contoso.com' } |
                    Should -Throw '*The resolved domain*does not match the requested domain*'
            }
        }

        It 'Pass-through validation failures preserve the established session' {
            InModuleScope Maester {
                $__MtSession.ADConnection = [PSCustomObject]@{
                    Connected         = $true
                    ProtocolValidated = $true
                    ResolvedServer    = 'dc02.contoso.com'
                }

                { Connect-MtAdTarget -ActiveDirectoryServer 'dc01.contoso.com' -ActiveDirectoryDomain 'contoso.com' -PassThru } |
                    Should -Throw '*The resolved domain*does not match the requested domain*'
                $__MtSession.ADConnection.Connected | Should -BeTrue
                $__MtSession.ADConnection.ProtocolValidated | Should -BeTrue
                $__MtSession.ADConnection.ResolvedServer | Should -Be 'dc02.contoso.com'
            }
        }
    }

    Describe 'Domain name as server selector' {
        BeforeEach {
            InModuleScope Maester {
                $__MtSession.ADConnection = $null
            }

            Mock Test-MtAdProtocolPrerequisites -ModuleName Maester {
                return [PSCustomObject]@{
                    IsReady              = $true
                    AuthModes            = @('Negotiate', 'Kerberos', 'Ntlm', 'Basic')
                    TlsModes             = @('Ldaps', 'StartTls')
                    PlatformProfile      = 'WindowsPS7'
                    MissingPrerequisites = @()
                }
            }
            Mock New-MtLdapConnection -ModuleName Maester {
                $id = New-Object System.DirectoryServices.Protocols.LdapDirectoryIdentifier @('localhost', 636, $false, $false)
                return New-Object System.DirectoryServices.Protocols.LdapConnection @($id)
            }
            Mock Get-MtLdapRootDse -ModuleName Maester {
                return [PSCustomObject]@{
                    DistinguishedName          = ''
                    DefaultNamingContext       = 'DC=contoso,DC=com'
                    ConfigurationNamingContext = 'CN=Configuration,DC=contoso,DC=com'
                    SchemaNamingContext        = 'CN=Schema,CN=Configuration,DC=contoso,DC=com'
                    DnsHostName                = 'dc01.contoso.com'
                    ForestFunctionality        = 7
                    DomainFunctionality        = 7
                    NamingContexts             = @('DC=contoso,DC=com', 'CN=Configuration,DC=contoso,DC=com', 'CN=Schema,CN=Configuration,DC=contoso,DC=com')
                    SupportedLdapVersion       = @(3)
                    SupportedSaslMechanisms    = @('GSSAPI', 'GSS-SPNEGO')
                }
            }
            Mock Invoke-MtLdapSearch -ModuleName Maester {
                return @(
                    [PSCustomObject]@{
                        dnsRoot     = 'contoso.com'
                        nCName      = 'DC=contoso,DC=com'
                        trustParent = $null
                    }
                )
            }
        }

        AfterEach {
            InModuleScope Maester {
                $__MtSession.ADConnection = $null
            }
        }

        It 'Passing a domain name as -ActiveDirectoryServer should succeed when the resolved DC is within that domain' {
            InModuleScope Maester {
                Connect-MtAdTarget -ActiveDirectoryServer 'contoso.com'
                $__MtSession.ADConnection.ResolvedServer | Should -Be 'dc01.contoso.com'
                $__MtSession.ADConnection.ResolvedDomain | Should -Be 'contoso.com'
                $__MtSession.ADConnection.Connected | Should -BeTrue
            }
        }

        It 'Passing a CNAME alias in the same domain as -ActiveDirectoryServer should succeed' {
            InModuleScope Maester {
                Connect-MtAdTarget -ActiveDirectoryServer 'ad-test.contoso.com'
                $__MtSession.ADConnection.ResolvedServer | Should -Be 'dc01.contoso.com'
                $__MtSession.ADConnection.ResolvedDomain | Should -Be 'contoso.com'
                $__MtSession.ADConnection.Connected | Should -BeTrue
            }
        }
    }

    Describe 'Non-Windows implicit targeting' {
        BeforeEach {
            InModuleScope Maester {
                $__MtSession.ADConnection = $null
            }

            Mock Test-MtAdProtocolPrerequisites -ModuleName Maester {
                return [PSCustomObject]@{
                    IsReady              = $true
                    AuthModes            = @('Negotiate', 'Kerberos', 'Basic')
                    TlsModes             = @('Ldaps', 'StartTls')
                    PlatformProfile      = 'LinuxPS7'
                    MissingPrerequisites = @()
                }
            }
        }

        AfterEach {
            InModuleScope Maester {
                $__MtSession.ADConnection = $null
            }
        }

        It 'On Linux/Mac, ambient discovery without explicit credentials should fail gracefully' {
            InModuleScope Maester {
                { Connect-MtAdTarget } |
                    Should -Throw '*Non-Windows platforms require an explicit Active Directory endpoint*'
            }
        }
    }

    Describe 'IP/SPN mismatch' {
        BeforeEach {
            InModuleScope Maester {
                $__MtSession.ADConnection = $null
            }

            Mock Test-MtAdProtocolPrerequisites -ModuleName Maester {
                return [PSCustomObject]@{
                    IsReady              = $true
                    AuthModes            = @('Negotiate', 'Kerberos', 'Ntlm', 'Basic')
                    TlsModes             = @('Ldaps', 'StartTls')
                    PlatformProfile      = 'WindowsPS7'
                    MissingPrerequisites = @()
                }
            }
            Mock New-MtLdapConnection -ModuleName Maester {
                param($Server)
                if ($Server -match '^\d+\.\d+\.\d+\.\d+$') {
                    throw "SPN mismatch: cannot form service principal name for IP address $Server"
                }
                $id = New-Object System.DirectoryServices.Protocols.LdapDirectoryIdentifier @('localhost', 636, $false, $false)
                return New-Object System.DirectoryServices.Protocols.LdapConnection @($id)
            }
        }

        AfterEach {
            InModuleScope Maester {
                $__MtSession.ADConnection = $null
            }
        }

        It 'Connecting by IP address with Negotiate auth should fail with SPN mismatch' {
            InModuleScope Maester {
                { Connect-MtAdTarget -ActiveDirectoryServer '192.168.1.1' } |
                    Should -Throw '*SPN mismatch*'
            }
        }
    }

    Describe 'Failed category collection sets property to $null' {
        BeforeEach {
            InModuleScope Maester {
                $__MtSession.ADConnection = $null
                Clear-MtADCache
            }

            Mock Test-MtAdProtocolPrerequisites -ModuleName Maester {
                return [PSCustomObject]@{
                    IsReady              = $true
                    AuthModes            = @('Negotiate', 'Kerberos', 'Ntlm', 'Basic')
                    TlsModes             = @('Ldaps', 'StartTls')
                    PlatformProfile      = 'WindowsPS7'
                    MissingPrerequisites = @()
                }
            }
            Mock New-MtLdapConnection -ModuleName Maester {
                $id = New-Object System.DirectoryServices.Protocols.LdapDirectoryIdentifier @('localhost', 636, $false, $false)
                return New-Object System.DirectoryServices.Protocols.LdapConnection @($id)
            }
            Mock Get-MtLdapRootDse -ModuleName Maester {
                return [PSCustomObject]@{
                    DistinguishedName          = ''
                    DefaultNamingContext       = 'DC=contoso,DC=com'
                    ConfigurationNamingContext = 'CN=Configuration,DC=contoso,DC=com'
                    SchemaNamingContext        = 'CN=Schema,CN=Configuration,DC=contoso,DC=com'
                    DnsHostName                = 'dc01.contoso.com'
                    ForestFunctionality        = 7
                    DomainFunctionality        = 7
                    NamingContexts             = @('DC=contoso,DC=com', 'CN=Configuration,DC=contoso,DC=com', 'CN=Schema,CN=Configuration,DC=contoso,DC=com')
                    SupportedLdapVersion       = @(3)
                    SupportedSaslMechanisms    = @('GSSAPI', 'GSS-SPNEGO')
                }
            }
            $script:invokeMtLdapSearchShouldThrow = $false
            Mock Invoke-MtLdapSearch -ModuleName Maester {
                if ($script:invokeMtLdapSearchShouldThrow) {
                    throw 'Simulated LDAP query failure'
                }
                return @()
            }
        }

        AfterEach {
            InModuleScope Maester {
                $__MtSession.ADConnection = $null
                Clear-MtADCache
            }
        }

        It 'When Invoke-MtLdapSearch throws during category collection, the property is $null in domain state' {
            InModuleScope Maester {
                Connect-MtAdTarget -ActiveDirectoryServer 'dc01.contoso.com' | Out-Null

                $script:invokeMtLdapSearchShouldThrow = $true

                $result = Get-MtADDomainState -Categories @('Computers') -Refresh

                $result | Should -Not -BeNullOrEmpty
                $result.Computers | Should -Be $null
            }
        }
    }
}
