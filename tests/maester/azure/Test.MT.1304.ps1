function Test-MtKeyVaultCertificateExportableKey {
    <#
    .SYNOPSIS
    Enabled Key Vault certificate policies should prevent private-key export.
    .DESCRIPTION
    Enabled latest Key Vault certificate policies disable private-key export.
    Reads the configured inventory and returns a single Boolean; missing or malformed evidence is an error.
    #>
    [MaesterTest(
        Id = 'MT.1304',
        Title = 'Enabled Key Vault certificate policies should prevent private-key export.',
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
        $exportable = Get-MtPkiProperty $record.Policy 'key_props.exportable'
        if ($exportable -isnot [bool]) { throw 'Key Vault exportable must be Boolean.' }
        $observed = "Exportable=$exportable"
        $compliant = -not $exportable
        [pscustomobject]@{
            Name = $record.Name; Id = $record.Id; Observed = $observed
            Expected = "Exportable=false"; Compliant = $compliant
        }
    })
    return Add-MtPkiResultDetail -Rows $rows -Summary 'Enabled latest Key Vault certificate policies disable private-key export.'
}
