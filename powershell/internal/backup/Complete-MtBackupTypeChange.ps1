function Complete-MtBackupTypeChange {
    <#
    .SYNOPSIS
    Internal: Counts the objects of a type that the last snapshot had and this run did not store, as removed.

    .DESCRIPTION
    Called once a type is read. The removed objects are counted only when this run read the type's whole list
    (-Comparable: status complete or partial, as Compare-MtBackup compares them); a type that could not be read has
    removed nothing, and is not compared. Returns the counter.

    .EXAMPLE
    Complete-MtBackupTypeChange -Counter $counter -Comparable

    Counts the objects that are gone since the last snapshot.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Updates an in-memory counter only.')]
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        # From New-MtBackupChangeCounter.
        [Parameter(Mandatory)]
        [hashtable] $Counter,

        # This run read the type's list in full (complete or partial).
        [Parameter()]
        [switch] $Comparable
    )

    if (-not $Counter.Compared) { return $Counter }
    if (-not $Comparable) {
        # Nothing to compare: the read failed, so its objects are not reported as removed.
        $Counter.Compared = $false
        $Counter.Reason = 'not read in full in this run'
        $Counter.Added = $Counter.Changed = $Counter.Unchanged = $Counter.Removed = 0
        return $Counter
    }
    $removed = 0
    foreach ($key in $Counter.Previous.Keys) { if (-not $Counter.Seen.Contains($key)) { $removed++ } }
    $Counter.Removed = $removed
    return $Counter
}
