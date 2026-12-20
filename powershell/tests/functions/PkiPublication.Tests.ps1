BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force -WarningAction SilentlyContinue
}

Describe 'Certificate inventory and publication' {
    It 'does not approve or send LDAP credentials to a foreign publication host' {
        InModuleScope Maester {
            Mock Get-MtADDomainState { [pscustomobject]@{ ProtocolEvidence = @{ ResolvedServer = 'dc.example.test' }; RootDSE = @{ ConfigurationNamingContext = 'CN=Configuration,DC=example,DC=test' } } }
            Mock New-MtLdapConnection { throw 'No connection is permitted' }
            { Get-MtAdPkiPublicationContent -Publication @{ Uri = 'ldap://other.example.test/CN=CA,CN=AIA,CN=Public%20Key%20Services,CN=Services,CN=Configuration,DC=example,DC=test?cACertificate?base'; Kind = 'Aia' } } | Should -Throw '*outside the connected AD target*'
            Should -Invoke New-MtLdapConnection -Times 0
        }
    }
    It 'rejects a mixed PEM bundle instead of silently omitting its malformed certificate' {
        $key = [Security.Cryptography.RSA]::Create(2048)
        try {
            $request = [Security.Cryptography.X509Certificates.CertificateRequest]::new('CN=Inventory', $key, [Security.Cryptography.HashAlgorithmName]::SHA256, [Security.Cryptography.RSASignaturePadding]::Pkcs1)
            $cert = $request.CreateSelfSigned([DateTimeOffset]::UtcNow.AddDays(-1), [DateTimeOffset]::UtcNow.AddDays(30))
            try {
                $path = Join-Path $TestDrive 'incomplete.pem'
                [IO.File]::WriteAllText($path, $cert.ExportCertificatePem() + "`n-----BEGIN CERTIFICATE-----`ninvalid!`n-----END CERTIFICATE-----`n")
                $result = Invoke-MtTest -Id 'MT.1309' -Parameter @{ CertificatePaths = @($path) }
                $result.Result.ToString() | Should -Be 'Error'
                $result.ReasonDetail | Should -BeLike '*inventory is incomplete*'
            } finally { $cert.Dispose() }
        } finally { $key.Dispose() }
    }
}
