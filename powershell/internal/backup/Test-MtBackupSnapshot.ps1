function Test-MtBackupSnapshot {
    <#
    .SYNOPSIS
    Internal: Tells whether the backup store already holds a snapshot with an id.

    .DESCRIPTION
    The seam to store.SnapshotExists(string snapshotId). Backup-MtTenant asks while it holds the tenant's lock, before
    it names its snapshot, so two runs that start in the same second get different ids.

    .EXAMPLE
    Test-MtBackupSnapshot -Store $store -SnapshotId '20261226T014500Z_fa4efa4e-0000-4000-8000-000000000000'

    Returns $true when the store has a manifest for that snapshot.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # The store, from Get-MtBackupStore.
        [Parameter(Mandatory)]
        [object] $Store,

        # The snapshot id to look for.
        [Parameter(Mandatory)]
        [string] $SnapshotId
    )

    return [bool]$Store.SnapshotExists($SnapshotId)
}
