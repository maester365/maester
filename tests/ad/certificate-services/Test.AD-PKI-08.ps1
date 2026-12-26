function Test-MtAdCaCertificateSignature {
    <#
    .SYNOPSIS
    Published Enterprise CA certificates should avoid weak signature algorithms.
    .DESCRIPTION
    Published Enterprise CA certificates avoid weak signatures.
    Reads the configured inventory and returns a single Boolean; missing or malformed evidence is an error.
    #>
    [MaesterTest(
        Id = 'AD-PKI-08',
        Title = 'Published Enterprise CA certificates should avoid weak signature algorithms.',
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
    param()

    $records = @(Get-MtAdCaCertificate)
    $rows = @(foreach ($record in $records) {
        $cert = $record.Certificate
        $observed = $cert.SignatureAlgorithm
        $compliant = Test-MtCertificateSignatureStrength -Certificate $cert
        [pscustomobject]@{
            Name = $record.Name; Id = $record.Id; Observed = $observed
            Expected = "Recognized SHA-2, SHA-3, EdDSA or standardized PQ signature"; Compliant = $compliant
        }
    })
    return Add-MtPkiResultDetail -Rows $rows -Summary 'Published Enterprise CA certificates avoid weak signatures.'
}
