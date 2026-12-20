function Test-MtAdCaCertificateKeyStrength {
    <#
    .SYNOPSIS
    Published Enterprise CA certificates should use strong public keys.
    .DESCRIPTION
    Published Enterprise CA certificates use strong public keys.
    Reads the configured inventory and returns a single Boolean; missing or malformed evidence is an error.
    #>
    [MaesterTest(
        Id = 'AD-PKI-09',
        Title = 'Published Enterprise CA certificates should use strong public keys.',
        Product = 'ad',
        Feature = 'certificate-services',
        Area = 'authentication',
        ResourceType = 'CertificateAuthority',
        Severity = 'Medium',
        UserImpact = 'Medium',
        ImplementationCost = 'High',
        Mitre = 'T1649',
        Control = 'nist-800-53-r5:SC-17',
        Service = 'ActiveDirectory',
        Permission = 'ActiveDirectory:Ldap:Configuration/*:ReadProperty',
        Lifecycle = 'Preview',
        Author = 'FiraSenax'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Minimum RSA public-key length, in bits.
        [ValidateRange(2048, 16384)]
        [int] $MinimumRsaKeyBits = 2048,
        # Minimum elliptic-curve public-key length, in bits.
        [ValidateRange(256, 521)]
        [int] $MinimumEcKeyBits = 256
    )

    $records = @(Get-MtAdCaCertificate)
    $rows = @(foreach ($record in $records) {
        $cert = $record.Certificate
        $observed = "$($cert.Algorithm) / $($cert.KeySize) bits / $($cert.PublicKeyOid)"
        $compliant = Test-MtCertificateKeyStrength -Certificate $cert -MinimumRsaKeyBits $MinimumRsaKeyBits -MinimumEcKeyBits $MinimumEcKeyBits
        [pscustomobject]@{
            Name = $record.Name; Id = $record.Id; Observed = $observed
            Expected = "RSA >= $MinimumRsaKeyBits bits; EC >= $MinimumEcKeyBits bits; recognized modern alternatives"; Compliant = $compliant
        }
    })
    return Add-MtPkiResultDetail -Rows $rows -Summary 'Published Enterprise CA certificates use strong public keys.'
}
