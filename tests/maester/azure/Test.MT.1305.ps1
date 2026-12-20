function Test-MtKeyVaultCertificateKeyReuse {
    <#
    .SYNOPSIS
    Enabled Key Vault certificate policies should generate a new key on renewal.
    .DESCRIPTION
    Enabled latest Key Vault certificate policies rotate keys on renewal.
    Reads the configured inventory and returns a single Boolean; missing or malformed evidence is an error.
    #>
    [MaesterTest(
        Id = 'MT.1305',
        Title = 'Enabled Key Vault certificate policies should generate a new key on renewal.',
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
        $reuse = Get-MtPkiProperty $record.Policy 'key_props.reuse_key'
        if ($reuse -isnot [bool]) { throw 'Key Vault reuse_key must be Boolean.' }
        $observed = "ReuseKey=$reuse"
        $compliant = -not $reuse
        [pscustomobject]@{
            Name = $record.Name; Id = $record.Id; Observed = $observed
            Expected = "ReuseKey=false"; Compliant = $compliant
        }
    })
    return Add-MtPkiResultDetail -Rows $rows -Summary 'Enabled latest Key Vault certificate policies rotate keys on renewal.'
}
