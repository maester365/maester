function Test-MtAdCaPqcInventory {
    <#
    .SYNOPSIS
    Inventories published Enterprise CA certificate algorithms for PQC migration planning.
    #>
    [MaesterTest(
        Id = 'AD-PKI-10',
        Title = 'Enterprise CA certificate algorithms should be inventoried for PQC migration planning.',
        Product = 'ad',
        Feature = 'certificate-services',
        Area = 'infrastructure',
        ResourceType = 'CertificateAuthority',
        Severity = 'Info',
        Mitre = 'None',
        Control = 'nist-800-53-r5:CM-8',
        Service = 'ActiveDirectory',
        Permission = 'ActiveDirectory:Ldap:Configuration/*:ReadProperty',
        Lifecycle = 'Preview',
        Author = 'FiraSenax'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Organizational RSA key-size target, in bits, for informational migration advisories.
        [ValidateRange(2048, 16384)]
        [int] $RecommendedRsaKeyBits = 3072,
        # Organizational elliptic-curve key-size target, in bits, for informational migration advisories.
        [ValidateRange(256, 521)]
        [int] $RecommendedEcKeyBits = 256
    )

    return Add-MtPqcInventoryDetail -Certificates @(Get-MtAdCaCertificate) -RecommendedRsaKeyBits $RecommendedRsaKeyBits -RecommendedEcKeyBits $RecommendedEcKeyBits
}
