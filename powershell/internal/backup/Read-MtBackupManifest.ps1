function Read-MtBackupManifest {
    <#
    .SYNOPSIS
    Internal: Reads a snapshot's manifest from the backup store, as an object.

    .DESCRIPTION
    The seam to store.ReadManifest(string snapshotId). Returns the manifest parsed with ConvertFrom-Json.

    .EXAMPLE
    Read-MtBackupManifest -Store $store -SnapshotId '20261226T014500Z_fa4efa4e-0000-4000-8000-000000000000'

    Returns the manifest of that snapshot.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        # The store, from Get-MtBackupStore.
        [Parameter(Mandatory)]
        [object] $Store,

        # The snapshot to read.
        [Parameter(Mandatory)]
        [string] $SnapshotId
    )

    $json = $Store.ReadManifest($SnapshotId)
    if ([string]::IsNullOrWhiteSpace($json)) { throw "The backup store has no snapshot '$SnapshotId'." }
    return ConvertFrom-Json -InputObject $json -Depth 100
}
