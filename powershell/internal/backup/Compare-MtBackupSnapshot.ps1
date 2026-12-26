function Compare-MtBackupSnapshot {
    <#
    .SYNOPSIS
    Internal: Returns the changes between two snapshots in a backup store.

    .DESCRIPTION
    The seam to MtBackupDiff.Compare(MtBackupStore store, string fromSnapshotId, string toSnapshotId). Returns the
    engine's changes (Type, Key, Name, Change, Paths).

    .EXAMPLE
    Compare-MtBackupSnapshot -Store $store -From $older -To $newer

    Returns what was added, removed or changed between the two snapshots.
    #>
    [CmdletBinding()]
    [OutputType([object], [object[]])]
    param(
        # The store, from Get-MtBackupStore.
        [Parameter(Mandatory)]
        [object] $Store,

        # The older snapshot.
        [Parameter(Mandatory)]
        [string] $From,

        # The newer snapshot.
        [Parameter(Mandatory)]
        [string] $To
    )

    Assert-MtBackupEngine
    return @([Maester.Engine.Backup.MtBackupDiff]::Compare($Store, $From, $To))
}
