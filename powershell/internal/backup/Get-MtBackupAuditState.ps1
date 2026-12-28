function Get-MtBackupAuditState {
    <#
    .SYNOPSIS
    Internal: What Backup-MtAuditHistory has read of a tenant's audit sources (audit/<tenant>/state.json).

    .DESCRIPTION
    For each source: until when it was read (readTo, the start of the next incremental read), how far back it has been
    read (readFrom), and how its last read ended (status: complete, forbidden, notLicensed or failed, with a detail).
    Returns an empty state when the tenant's audit history has not been read yet.

    .EXAMPLE
    (Get-MtBackupAuditState -Root $root -TenantId $tenantId).sources.entra.readTo

    Returns the time the Entra audit log was last read up to.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The full path of the store's root folder.
        [Parameter(Mandatory)]
        [string] $Root,

        # The tenant, a GUID.
        [Parameter(Mandatory)]
        [string] $TenantId
    )

    $file = [System.IO.Path]::Combine((Get-MtBackupAuditFolder -Root $Root -TenantId $TenantId), 'state.json')
    if ([System.IO.File]::Exists($file)) {
        try {
            $state = [System.IO.File]::ReadAllText($file) | ConvertFrom-Json -Depth 20 -ErrorAction Stop
            if ($state.sources) { return $state }
        } catch {
            Write-Warning "The audit history state of $TenantId could not be read; the sources are read again in full."
        }
    }
    return [pscustomobject]@{ formatVersion = '1.0.0'; tenantId = $TenantId; sources = [pscustomobject]@{} }
}
