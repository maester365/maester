function Test-MtKeyVaultCertificateSignature {
    <#
    .SYNOPSIS
    Enabled Key Vault certificates should avoid weak signature algorithms.
    .DESCRIPTION
    Enabled latest Key Vault certificate versions avoid weak signatures.
    Reads the configured inventory and returns a single Boolean; missing or malformed evidence is an error.
    #>
    [MaesterTest(
        Id = 'MT.1307',
        Title = 'Enabled Key Vault certificates should avoid weak signature algorithms.',
        Product = 'azure',
        Feature = 'key-vault',
        Area = 'data-protection',
        ResourceType = 'AzureResource',
        Severity = 'Medium',
        UserImpact = 'Medium',
        ImplementationCost = 'Medium',
        Mitre = 'T1649',
        Control = 'nist-800-53-r5:SC-17',
        Service = 'Azure',
        Permission = 'Azure:Role:Key Vault Reader',
        Lifecycle = 'Preview',
        Author = 'FiraSenax'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # HTTPS origins of the Key Vaults to inventory; the configured inventory defines the assessment scope.
        [string[]] $VaultUris
    )

    $records = @(Get-MtKeyVaultCertificate -VaultUris $VaultUris)
    $rows = @(foreach ($record in $records) {
        $cert = $record.Certificate
        $observed = $cert.SignatureAlgorithm
        $compliant = Test-MtCertificateSignatureStrength -Certificate $cert
        [pscustomobject]@{
            Name = $record.Name; Id = $record.Id; Observed = $observed
            Expected = "Recognized SHA-2, SHA-3, EdDSA or standardized PQ signature"; Compliant = $compliant
        }
    })
    return Add-MtPkiResultDetail -Rows $rows -Summary 'Enabled latest Key Vault certificate versions avoid weak signatures.'
}
