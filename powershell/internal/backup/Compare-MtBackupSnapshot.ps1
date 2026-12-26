function Compare-MtBackupSnapshot {
    <#
    .SYNOPSIS
    Internal: Returns the changes between two snapshots in a backup store.

    .DESCRIPTION
    The seam to MtBackupDiff.Compare(MtBackupStore store, string fromSnapshotId, string toSnapshotId). Returns the
    engine's changes (Type, Key, Name, Change, Paths).

    A type read with a different scope in the two snapshots is not compared either: its type record names the scope
    (scope cloudOnly: Backup-MtTenant -CloudUsersAndGroupsOnly left out the users or groups synced from on-premises
    Active Directory; no scope: every object). Its objects are left out of the engine's changes and it gives one
    NotCompared row, with Detail such as "complete (all) → complete (cloud only)", instead of every synced object as
    Removed or Added.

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
    $changes = @([Maester.Engine.Backup.MtBackupDiff]::Compare($Store, $From, $To))

    # The scope of each type that a snapshot read in full: '' for every object, or the scope its record names.
    $readScopes = {
        param([string] $SnapshotId)
        $scopes = @{}
        foreach ($record in @((Read-MtBackupManifest -Store $Store -SnapshotId $SnapshotId).types)) {
            if ($null -eq $record -or -not [Maester.Engine.Backup.MtBackupDiff]::IsComparable([string]$record.status)) { continue }
            $scopes[[string]$record.type] = [pscustomobject]@{ Status = [string]$record.status; Scope = [string]$record.scope }
        }
        $scopes
    }
    $fromScopes = & $readScopes $From
    $toScopes = & $readScopes $To
    $scopeLabel = { param([string] $Scope) if ($Scope -eq 'cloudOnly') { 'cloud only' } elseif ($Scope) { $Scope } else { 'all' } }
    $notCompared = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::Ordinal)
    foreach ($typeName in $fromScopes.Keys) {
        $later = $toScopes[$typeName]
        $earlier = $fromScopes[$typeName]
        if ($null -eq $later -or [string]::Equals($earlier.Scope, $later.Scope, [System.StringComparison]::Ordinal)) { continue }
        $row = [Maester.Engine.Backup.MtBackupChange]::new()
        $row.Type = $typeName
        $row.Key = ''
        $row.Change = [Maester.Engine.Backup.MtBackupChangeKind]::NotCompared
        $row.Paths = [string[]]@()
        $row.FromStatus = $earlier.Status
        $row.ToStatus = $later.Status
        $row.Detail = '{0} ({1}) {2} {3} ({4})' -f $earlier.Status, (& $scopeLabel $earlier.Scope), [char]0x2192, $later.Status, (& $scopeLabel $later.Scope)
        $notCompared[$typeName] = $row
    }
    if ($notCompared.Count -eq 0) { return $changes }

    $result = [System.Collections.Generic.List[object]]::new()
    foreach ($change in $changes) { if (-not $notCompared.ContainsKey([string]$change.Type)) { $result.Add($change) } }
    foreach ($row in $notCompared.Values) { $result.Add($row) }
    $result.Sort([System.Comparison[object]] {
            param($left, $right)
            $order = [string]::CompareOrdinal([string]$left.Type, [string]$right.Type)
            if ($order -ne 0) { $order } else { [string]::CompareOrdinal([string]$left.Key, [string]$right.Key) }
        })
    return $result.ToArray()
}
