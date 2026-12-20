function Test-MtKeyVaultCertificateKeyStrength {
    <#
    .SYNOPSIS
    Enabled Key Vault certificates should use strong public keys.
    .DESCRIPTION
    Enabled latest Key Vault certificate versions use strong public keys.
    Reads the configured inventory and returns a single Boolean; missing or malformed evidence is an error.
    #>
    [MaesterTest(
        Id = 'MT.1303',
        Title = 'Enabled Key Vault certificates should use strong public keys.',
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
        [string[]] $VaultUris,
        # Minimum RSA public-key length, in bits.
        [ValidateRange(2048, 16384)]
        [int] $MinimumRsaKeyBits = 2048,
        # Minimum elliptic-curve public-key length, in bits.
        [ValidateRange(256, 521)]
        [int] $MinimumEcKeyBits = 256
    )

    $records = @(Get-MtKeyVaultCertificate -VaultUris $VaultUris)
    $rows = @(foreach ($record in $records) {
        $cert = $record.Certificate
        $observed = "$($cert.Algorithm) / $($cert.KeySize) bits / $($cert.PublicKeyOid)"
        $compliant = Test-MtCertificateKeyStrength -Certificate $cert -MinimumRsaKeyBits $MinimumRsaKeyBits -MinimumEcKeyBits $MinimumEcKeyBits
        [pscustomobject]@{
            Name = $record.Name; Id = $record.Id; Observed = $observed
            Expected = "RSA >= $MinimumRsaKeyBits bits; EC >= $MinimumEcKeyBits bits; recognized modern alternatives"; Compliant = $compliant
        }
    })
    return Add-MtPkiResultDetail -Rows $rows -Summary 'Enabled latest Key Vault certificate versions use strong public keys.'
}
