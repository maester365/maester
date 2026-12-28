function Get-MtBackupAuditFolder {
    <#
    .SYNOPSIS
    Internal: The folder of a tenant's audit history in a backup store, audit/<tenant id>.

    .DESCRIPTION
    The audit history sits next to the snapshots, in its own folder per tenant: one JSON Lines file a month
    (<yyyy-MM>.jsonl) and state.json. The tenant id must be a GUID, so the path stays inside the store.

    .EXAMPLE
    Get-MtBackupAuditFolder -Root ./maester-backup -TenantId 'fa4efa4e-0000-4000-8000-000000000000'

    Returns the full path of ./maester-backup/audit/fa4efa4e-0000-4000-8000-000000000000.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The full path of the store's root folder.
        [Parameter(Mandatory)]
        [string] $Root,

        # The tenant, a GUID.
        [Parameter(Mandatory)]
        [string] $TenantId
    )

    $guid = [guid]::Empty
    if (-not [guid]::TryParse($TenantId, [ref] $guid)) { throw "'$TenantId' is not a tenant id." }
    return [System.IO.Path]::Combine([System.IO.Path]::GetFullPath($Root), 'audit', $guid.ToString('D'))
}
