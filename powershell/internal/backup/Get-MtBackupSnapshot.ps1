function Get-MtBackupSnapshot {
    <#
    .SYNOPSIS
    Internal: Lists the snapshots in a backup store, oldest first.

    .DESCRIPTION
    The seam to store.ListSnapshots(string tenantId). Returns each snapshot's id; the commands read the details they
    show from the snapshot's manifest, so they depend on no other property of MtBackupSnapshotInfo.

    .EXAMPLE
    Get-MtBackupSnapshot -Store $store -TenantId $tenantId

    Returns the ids of the tenant's snapshots, oldest first.
    #>
    [CmdletBinding()]
    [OutputType([string], [string[]], [object[]])]
    param(
        # The store, from Get-MtBackupStore.
        [Parameter(Mandatory)]
        [object] $Store,

        # Only the snapshots of this tenant.
        [Parameter()]
        [AllowNull()]
        [AllowEmptyString()]
        [string] $TenantId
    )

    # PowerShell passes $null to a .NET string parameter as an empty string; [NullString]::Value passes null.
    $snapshots = if ([string]::IsNullOrEmpty($TenantId)) { $Store.ListSnapshots([NullString]::Value) } else { $Store.ListSnapshots($TenantId) }
    $ids = foreach ($info in @($snapshots)) {
        if ($null -eq $info) { continue }
        if ($info -is [string]) { $info } else { [string]$info.SnapshotId }
    }
    # A snapshot id starts with its UTC start time (yyyyMMddTHHmmssZ), so ordinal order is time order.
    [string[]] $sorted = @($ids | Where-Object { $_ } | Select-Object -Unique)
    [System.Array]::Sort($sorted, [System.StringComparer]::Ordinal)
    return $sorted
}
