function Get-MtBackupServiceConnectionName {
    <#
    .SYNOPSIS
    Internal: The REST connection a cmdlet catalogue entry is read through: ExchangeOnline, SecurityCompliance, Teams or SharePointOnline.

    .DESCRIPTION
    A cmdlet entry names the endpoint its cmdlet runs against (exchange, compliance, teams, sharepoint). Backup-MtTenant
    reads them over REST with the token Set-MtServiceToken keeps for the service. Returns $null for an entry that is not a
    cmdlet entry.

    .EXAMPLE
    Get-MtBackupServiceConnectionName -Entry (Get-MtBackupCatalogue -Type 'purview/dlp-compliance-policy')

    Returns SecurityCompliance.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The catalogue entry, from Get-MtBackupCatalogue.
        [Parameter(Mandatory)]
        [object] $Entry
    )

    if ([string]$Entry.source.kind -ne 'cmdlet') { return $null }
    switch ([string]$Entry.source.endpoint) {
        'exchange' { return 'ExchangeOnline' }
        'compliance' { return 'SecurityCompliance' }
        'teams' { return 'Teams' }
        'sharepoint' { return 'SharePointOnline' }
    }
    return $null
}
