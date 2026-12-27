function Add-MtBackupTypeChange {
    <#
    .SYNOPSIS
    Internal: Counts one stored object as added, changed or unchanged against the last snapshot that read its type.

    .DESCRIPTION
    An object whose key the earlier snapshot does not have is added; one whose contentHash differs is changed (the
    contentHash leaves out the catalogue's volatile properties, as Compare-MtBackup does); any other is unchanged.
    Returns added, changed or unchanged, or $null when the counter compares nothing (first backup, another scope).

    .EXAMPLE
    Add-MtBackupTypeChange -Counter $counter -Key $ref.Key -ContentHash $ref.ContentHash

    Counts the object, and returns how it changed.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # From New-MtBackupChangeCounter.
        [Parameter(Mandatory)]
        [hashtable] $Counter,

        # The object's key.
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string] $Key,

        # The object's contentHash.
        [Parameter()]
        [AllowNull()]
        [AllowEmptyString()]
        [string] $ContentHash
    )

    $Counter.Objects++
    if (-not $Counter.Compared) { return $null }
    # A key stored twice is counted once.
    if (-not $Counter.Seen.Add($Key)) { return $null }
    $earlier = $null
    if (-not $Counter.Previous.TryGetValue($Key, [ref] $earlier)) {
        $Counter.Added++
        return 'added'
    }
    if ([string]::Equals($earlier, $ContentHash, [System.StringComparison]::Ordinal)) {
        $Counter.Unchanged++
        return 'unchanged'
    }
    $Counter.Changed++
    return 'changed'
}
