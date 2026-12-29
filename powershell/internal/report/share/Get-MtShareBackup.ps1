function Get-MtShareBackup {
    <#
    .SYNOPSIS
    Finds the backup of a tenant to lock into a shared report. Reads only: it never creates a store.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # Full path of the backup store's folder.
        [Parameter(Mandatory)]
        [string] $Path,

        # The report's tenant. A backup of another tenant is refused.
        [Parameter(Mandatory)]
        [string] $TenantId,

        # The snapshot to use. The latest whole one of the tenant when left out.
        [Parameter()]
        [string] $SnapshotId
    )

    # Opening a store creates one where there is none, so look for its marker file first.
    if (-not (Test-Path -LiteralPath (Join-Path $Path 'maester-backup.json') -PathType Leaf)) {
        throw "There is no backup store in '$Path'. Run Backup-MtTenant to take a backup, or lock the report without -BackupPath."
    }
    $store = Get-MtBackupStore -Path $Path

    if (-not $SnapshotId) {
        $SnapshotId = [Maester.Engine.Backup.Share.MtBackupShare]::FindSnapshot($store, $TenantId)
        if (-not $SnapshotId) {
            throw "The backup store in '$Path' has no finished backup of the report's tenant ($TenantId) that can be read. If Maester Pro encrypts this store, lock the report in Maester Pro."
        }
    }
    $snapshot = $store.ListSnapshots($TenantId) | Where-Object SnapshotId -EQ $SnapshotId
    if (-not $snapshot) { throw "The backup store in '$Path' has no backup '$SnapshotId' of the report's tenant ($TenantId)." }
    if ($snapshot.Status -notin 'complete', 'partial') { throw "The backup '$SnapshotId' can't be locked: its status is $($snapshot.Status)." }

    [pscustomobject]@{
        Store       = $store
        SnapshotId  = $snapshot.SnapshotId
        StartedAt   = [System.DateTimeOffset]::new([datetime]::SpecifyKind($snapshot.Timestamp, 'Utc'))
        # 'users' and 'devices', whichever this backup didn't read in full: their names can't be recognised.
        NotAllKnown = [Maester.Engine.Backup.Share.MtBackupShare]::NotAllKnown($store, $snapshot.SnapshotId)
    }
}
