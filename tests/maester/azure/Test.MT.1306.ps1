function Test-MtKeyVaultCertificateLifetimeAction {
    <#
    .SYNOPSIS
    Enabled Key Vault certificate policies should define an early lifecycle action.
    .DESCRIPTION
    Enabled latest Key Vault certificate policies define an early lifecycle action.
    Reads the configured inventory and returns a single Boolean; missing or malformed evidence is an error.
    #>
    [MaesterTest(
        Id = 'MT.1306',
        Title = 'Enabled Key Vault certificate policies should define an early lifecycle action.',
        Product = 'azure',
        Feature = 'key-vault',
        Area = 'infrastructure',
        ResourceType = 'AzureResource',
        Severity = 'Low',
        UserImpact = 'Low',
        ImplementationCost = 'Low',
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
        [string[]] $VaultUris
    )

    $records = @(Get-MtKeyVaultCertificate -VaultUris $VaultUris)
    $rows = @(foreach ($record in $records) {
        $actions = @(Get-MtPkiProperty $record.Policy 'lifetime_actions')
        $compliant = $false
        $descriptions = foreach ($action in $actions) {
            $kind = Get-MtPkiProperty $action 'action.action_type'
            $trigger = Get-MtPkiProperty $action 'trigger'
            $early = ($null -ne $trigger.days_before_expiry -and [int]$trigger.days_before_expiry -gt 0) -or ($null -ne $trigger.lifetime_percentage -and [int]$trigger.lifetime_percentage -gt 0 -and [int]$trigger.lifetime_percentage -lt 100)
            if ($kind -in 'AutoRenew', 'EmailContacts' -and $early) { $compliant = $true }
            "$kind / days=$($trigger.days_before_expiry) / lifetime%=$($trigger.lifetime_percentage)"
        }
        $observed = $descriptions -join '; '
        [pscustomobject]@{
            Name = $record.Name; Id = $record.Id; Observed = $observed
            Expected = "AutoRenew or EmailContacts triggered before expiration"; Compliant = $compliant
        }
    })
    return Add-MtPkiResultDetail -Rows $rows -Summary 'Enabled latest Key Vault certificate policies define an early lifecycle action.'
}
