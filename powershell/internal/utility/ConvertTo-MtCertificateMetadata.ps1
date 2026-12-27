function ConvertTo-MtCertificateMetadata {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Metadata is a mass noun describing one certificate.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)] [object] $Certificate
    )

    [byte[]] $bytes = if ($Certificate -is [string]) { [Convert]::FromBase64String($Certificate) } else { [byte[]]$Certificate }
    $cert = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new($bytes)
    try {
        $key = [System.Security.Cryptography.X509Certificates.RSACertificateExtensions]::GetRSAPublicKey($cert)
        $algorithm = 'RSA'
        if ($null -eq $key) {
            $key = [System.Security.Cryptography.X509Certificates.ECDsaCertificateExtensions]::GetECDsaPublicKey($cert)
            $algorithm = 'ECDSA'
        }
        try {
            [pscustomobject]@{
                PublicKeyOid = $cert.PublicKey.Oid.Value
                Thumbprint = $cert.Thumbprint
                Subject = $cert.Subject
                NotBefore = [DateTimeOffset]$cert.NotBefore.ToUniversalTime()
                NotAfter = [DateTimeOffset]$cert.NotAfter.ToUniversalTime()
                Algorithm = if ($null -eq $key) { 'Unsupported' } else { $algorithm }
                # Some OpenSSL providers override only the setter. PowerShell then treats the
                # property as write-only, but the inherited getter still reports the key size.
                KeySize = if ($null -ne $key) { $key.get_KeySize() } else { 0 }
                SignatureAlgorithm = $cert.SignatureAlgorithm.Value
            }
        } finally { if ($key) { $key.Dispose() } }
    } finally { $cert.Dispose() }
}
