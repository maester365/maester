BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force -WarningAction SilentlyContinue
}

Describe 'Public CA certificates and metadata' {
    It 'classifies classical, standardized PQ and unknown OIDs separately' {
        InModuleScope Maester {
            Get-MtPqcAlgorithmClass '1.2.840.113549.1.1.1' | Should -BeLike 'Classical*'
            Get-MtPqcAlgorithmClass '1.2.840.10045.2.1' | Should -BeLike 'Classical*'
            Get-MtPqcAlgorithmClass '2.16.840.1.101.3.4.3.18' | Should -BeLike 'ML-DSA*'
            Get-MtPqcAlgorithmClass '2.16.840.1.101.3.4.3.20' | Should -BeLike 'SLH-DSA*'
            Get-MtPqcAlgorithmClass '2.16.840.1.101.3.4.3.170' | Should -BeLike 'Unclassified*'
        }
    }
    It 'does not approve PSS without inspecting its parameters or an unknown signature' {
        InModuleScope Maester {
            Test-MtCertificateSignatureStrength ([pscustomobject]@{ SignatureAlgorithm = '1.2.840.113549.1.1.5' }) | Should -BeFalse
            Test-MtCertificateSignatureStrength ([pscustomobject]@{ SignatureAlgorithm = '1.2.840.113549.1.1.11' }) | Should -BeTrue
            { Test-MtCertificateSignatureStrength ([pscustomobject]@{ SignatureAlgorithm = '1.2.840.113549.1.1.10' }) } | Should -Throw '*manual review*'
            { Test-MtCertificateSignatureStrength ([pscustomobject]@{ SignatureAlgorithm = '9.9.9' }) } | Should -Throw '*manual review*'
        }
    }
    It 'reads the LDAP collector flattened byte vector as one complete certificate' {
        InModuleScope Maester {
            $key = [Security.Cryptography.RSA]::Create(2048)
            try {
                $request = [Security.Cryptography.X509Certificates.CertificateRequest]::new('CN=CA', $key, [Security.Cryptography.HashAlgorithmName]::SHA256, [Security.Cryptography.RSASignaturePadding]::Pkcs1)
                $cert = $request.CreateSelfSigned([DateTimeOffset]::UtcNow.AddDays(-1), [DateTimeOffset]::UtcNow.AddDays(365))
                try {
                    $script:pkiRawBytes = [object[]]$cert.RawData
                    Mock Get-MtAdPkiConfiguration { [pscustomobject]@{ EnterpriseCAs = @([pscustomobject]@{ name = 'CA'; cACertificate = $script:pkiRawBytes }) } }
                    $rows = @(Get-MtAdCaCertificate)
                    $rows.Count | Should -Be 1
                    $rows[0].Certificate.Thumbprint | Should -Be $cert.Thumbprint
                    $rows[0].Certificate.Algorithm | Should -Be 'RSA'
                    $rows[0].Certificate.KeySize | Should -Be 2048
                } finally { $cert.Dispose() }
            } finally { $key.Dispose() }
        }
    }

    It 'reads the public key size from an elliptic curve certificate' {
        InModuleScope Maester {
            $key = [Security.Cryptography.ECDsa]::Create([Security.Cryptography.ECCurve+NamedCurves]::nistP256)
            try {
                $request = [Security.Cryptography.X509Certificates.CertificateRequest]::new('CN=Example', $key, [Security.Cryptography.HashAlgorithmName]::SHA256)
                $cert = $request.CreateSelfSigned([DateTimeOffset]::UtcNow.AddDays(-1), [DateTimeOffset]::UtcNow.AddDays(1))
                try {
                    $metadata = ConvertTo-MtCertificateMetadata -Certificate $cert.RawData
                    $metadata.Algorithm | Should -Be 'ECDSA'
                    $metadata.KeySize | Should -Be 256
                } finally { $cert.Dispose() }
            } finally { $key.Dispose() }
        }
    }

    It 'keeps migration advisories informational and distinguishes configured targets' {
        InModuleScope Maester {
            Mock Add-MtTestResultDetail {}
            $certificate = [pscustomobject]@{ Algorithm = 'RSA'; KeySize = 2048; PublicKeyOid = '1.2.840.113549.1.1.1'; SignatureAlgorithm = '1.2.840.113549.1.1.11'; Thumbprint = 'A'; NotAfter = [datetime]::UtcNow.AddYears(1) }
            $items = @([pscustomobject]@{ Name = '<certificate>|'; Certificate = $certificate })
            Add-MtPqcInventoryDetail -Certificates $items | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter { $Investigate -and $Result -like '*RSA 2048*3072*' }
            Add-MtPqcInventoryDetail -Certificates $items -MinimumRsaKeyBits 2048 | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter { -not $Investigate -and $Result -like 'Well done*' }
        }
    }
    It 'requires positive RSA and EC key strength with exact configured boundaries' {
        InModuleScope Maester {
            Test-MtCertificateKeyStrength ([pscustomobject]@{ Algorithm = 'RSA'; KeySize = 2048 }) | Should -BeTrue
            Test-MtCertificateKeyStrength ([pscustomobject]@{ Algorithm = 'RSA'; KeySize = 2048 }) -MinimumRsaKeyBits 3072 | Should -BeFalse
            Test-MtCertificateKeyStrength ([pscustomobject]@{ Algorithm = 'ECDSA'; KeySize = 255 }) | Should -BeFalse
            { Test-MtCertificateKeyStrength ([pscustomobject]@{ Algorithm = 'Unsupported'; PublicKeyOid = '9.9.9' }) } | Should -Throw '*Unsupported*'
        }
    }
}
