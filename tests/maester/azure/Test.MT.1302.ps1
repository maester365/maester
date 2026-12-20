function Test-MtKeyVaultCertificateValidity {
    <#
    .SYNOPSIS
    Enabled Key Vault certificates should be currently valid with renewal time remaining.
    .DESCRIPTION
    Enabled latest Key Vault certificate versions have renewal time remaining.
    Reads the configured inventory and returns a single Boolean; missing or malformed evidence is an error.
    #>
    [MaesterTest(
        Id = 'MT.1302',
        Title = 'Enabled Key Vault certificates should be currently valid with renewal time remaining.',
        Product = 'azure',
        Feature = 'key-vault',
        Area = 'infrastructure',
        ResourceType = 'AzureResource',
        Severity = 'Low',
        UserImpact = 'Medium',
        ImplementationCost = 'Medium',
        Mitre = 'None',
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
        # Minimum remaining certificate validity, in days.
        [ValidateRange(0, 3650)]
        [int] $MinimumRemainingDays = 30
    )

    $records = @(Get-MtKeyVaultCertificate -VaultUris $VaultUris)
    $rows = @(foreach ($record in $records) {
        $cert = $record.Certificate
        $now = [DateTimeOffset]::UtcNow
        $observed = "$($cert.NotBefore.ToString('u')) to $($cert.NotAfter.ToString('u'))"
        $compliant = $cert.NotBefore -le $now -and $cert.NotAfter -gt $now.AddDays($MinimumRemainingDays)
        [pscustomobject]@{
            Name = $record.Name; Id = $record.Id; Observed = $observed
            Expected = "Currently valid and more than $MinimumRemainingDays days remaining"; Compliant = $compliant
        }
    })
    return Add-MtPkiResultDetail -Rows $rows -Summary 'Enabled latest Key Vault certificate versions have renewal time remaining.'
}
