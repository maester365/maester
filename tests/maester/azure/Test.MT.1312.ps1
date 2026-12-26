function Test-MtKeyVaultPqcInventory {
    <#
    .SYNOPSIS
    Inventories published Key Vault certificate algorithms for PQC migration planning.
    #>
    [MaesterTest(
        Id = 'MT.1312',
        Title = 'Key Vault certificate algorithms should be inventoried for PQC migration planning.',
        Product = 'azure',
        Feature = 'key-vault',
        Area = 'infrastructure',
        ResourceType = 'AzureResource',
        Severity = 'Info',
        Mitre = 'None',
        Control = 'nist-800-53-r5:CM-8',
        Service = 'Azure',
        Permission = 'Azure:Role:Key Vault Reader',
        Lifecycle = 'Preview',
        Author = 'FiraSenax'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # HTTPS origins of the Key Vaults included in this informational inventory.
        [string[]] $VaultUris,
        # Organizational RSA key-size target, in bits, for informational migration advisories.
        [ValidateRange(2048, 16384)]
        [int] $MinimumRsaKeyBits = 3072,
        # Organizational elliptic-curve key-size target, in bits, for informational migration advisories.
        [ValidateRange(256, 521)]
        [int] $MinimumEcKeyBits = 256
    )

    return Add-MtPqcInventoryDetail -Certificates @(Get-MtKeyVaultCertificate -VaultUris $VaultUris) -MinimumRsaKeyBits $MinimumRsaKeyBits -MinimumEcKeyBits $MinimumEcKeyBits
}
