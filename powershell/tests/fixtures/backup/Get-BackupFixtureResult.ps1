<#
.SYNOPSIS
Reads a backup store with the engine and returns what expected.json holds: each snapshot's objects and gaps, the changes
between consecutive snapshots, and the history and line blame of every object.

.DESCRIPTION
Used by Update-BackupFixtureExpected.ps1 to write expected.json, and by BackupFixture.Tests.ps1 to check a freshly built
fixture store against it. Needs Maester.Engine.dll loaded.

expected.json, top level:
- tenantId; snapshots: one entry per snapshot, oldest first, with day (0 is the first), snapshotId, status, types (the
  types the run read or tried, that is not skipped), objectCount, objectsByType (type -> count), gaps (type and
  reason), and objects (type, key, name, sha256, contentHash).
- changes: one entry per pair of consecutive snapshots (fromDay, toDay, from, to) with the changes MtBackupDiff.Compare
  reports (type, key, name, change, paths). Unchanged gaps give no change.
- histories: one entry per object (type, key) found in any snapshot, with name, its versions as
  MtBackupHistory.GetHistory gives them (version, contentHash, firstSnapshotId, lastSnapshotId, snapshotCount, change,
  paths, removedInSnapshotId), and blame: MtBackupHistory.Blame of its newest version, one [version, text] pair per line.

.EXAMPLE
./Get-BackupFixtureResult.ps1 -Path ./TestResults/backup-fixture | ConvertTo-Json -Depth 20
#>
[CmdletBinding()]
param(
    # The store folder.
    [Parameter(Mandatory)] [string] $Path
)

$ErrorActionPreference = 'Stop'
$store = [Maester.Engine.Backup.MtBackupStore]::Open($Path)
$snapshots = @($store.ListSnapshots())
$tenantIds = @($snapshots.TenantId | Sort-Object -Unique)
if ($tenantIds.Count -ne 1) { throw "The fixture store should hold one tenant; it holds $($tenantIds.Count)." }

$objectKeys = [System.Collections.Generic.SortedDictionary[string, object]]::new([System.StringComparer]::Ordinal)
$snapshotResults = for ($day = 0; $day -lt $snapshots.Count; $day++) {
    $manifest = $store.ReadManifest($snapshots[$day].SnapshotId) | ConvertFrom-Json -AsHashtable
    $byType = [ordered]@{}
    $objects = foreach ($type in $manifest.types) {
        if ($type.status -eq 'skipped') { continue }
        $byType[$type.type] = @($type.objects).Count
        foreach ($o in $type.objects) {
            $objectKeys["$($type.type)`n$($o.key)"] = @{ type = $type.type; key = $o.key }
            [ordered]@{ type = $type.type; key = $o.key; name = $o.name; sha256 = $o.sha256; contentHash = $o.contentHash }
        }
    }
    [ordered]@{
        day           = $day
        snapshotId    = $manifest.snapshotId
        status        = $manifest.status
        types         = $byType.Count
        objectCount   = @($objects).Count
        objectsByType = $byType
        gaps          = @($manifest.gaps | ForEach-Object { [ordered]@{ type = $_.type; reason = $_.reason } })
        objects       = @($objects)
    }
}

$changes = for ($day = 1; $day -lt $snapshots.Count; $day++) {
    $from = $snapshots[$day - 1].SnapshotId
    $to = $snapshots[$day].SnapshotId
    [ordered]@{
        fromDay = $day - 1
        toDay   = $day
        from    = $from
        to      = $to
        changes = @([Maester.Engine.Backup.MtBackupDiff]::Compare($store, $from, $to) | ForEach-Object {
                [ordered]@{ type = $_.Type; key = $_.Key; name = $_.Name; change = [string]$_.Change; paths = @($_.Paths) }
            })
    }
}

$histories = foreach ($entry in $objectKeys.Values) {
    $history = [Maester.Engine.Backup.MtBackupHistory]::GetHistory($store, $tenantIds[0], $entry.type, $entry.key, $null)
    [ordered]@{
        type     = $entry.type
        key      = $entry.key
        name     = $history.Name
        versions = @($history.Versions | ForEach-Object {
                [ordered]@{
                    version             = $_.Version
                    contentHash         = $_.ContentHash
                    firstSnapshotId     = $_.FirstSnapshotId
                    lastSnapshotId      = $_.LastSnapshotId
                    snapshotCount       = $_.SnapshotCount
                    change              = [string]$_.Change
                    paths               = @($_.Paths)
                    removedInSnapshotId = $_.RemovedInSnapshotId
                }
            })
        blame    = @([Maester.Engine.Backup.MtBackupHistory]::Blame($store, $history) | ForEach-Object { , @($_.Version, $_.Text) })
    }
}

[ordered]@{
    tenantId  = $tenantIds[0]
    snapshots = @($snapshotResults)
    changes   = @($changes)
    histories = @($histories)
}
