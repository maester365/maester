function Read-MtBackupDelta {
    <#
    .SYNOPSIS
    Internal: Reads a catalogue entry's Graph delta query (path/delta) and returns what it says about each object.

    .DESCRIPTION
    A delta query returns, page after page, the objects of a collection with their relationships inline
    (members@delta, owners@delta, manager@delta) and, on its last page, an @odata.deltaLink to read the next changes
    from. Backup-MtTenant uses it two ways (source.delta of the entry):

    - a full read (no -Link): every object with the ids of the relationships in source.delta.select, so a group's
      members and owners come from a few paged reads instead of two reads per group. An object can come back more than
      once (Graph splits a large membership over pages); its entries are added up. With -Latest and an entry that needs
      no relationship from it, the query asks only for the delta link ($deltatoken=latest): one request.
    - an incremental read (-Link, from Test-MtBackupDeltaLink): the changes since the snapshot that kept the link. An
      object that was deleted carries @removed; a relationship entry that was taken away carries @removed too.

    The query's $select is the entry's own select with the relationships added, for an incremental entry (so the
    delta link tracks every property the list reads), or only the relationships otherwise. It goes through
    Invoke-MtGraphRequest -OutputType Json, so it pages and caches like any read; a delta link names its own state token,
    so reading it again in a session returns the same changes and the same link from the cache.

    Returns Changes (an ordered dictionary: object id -> Removed (bool) and Children (relationship -> Add and Remove,
    sets of ids)), DeltaLink (the link of the last page, or $null) and Items (how many entries the read returned).

    .EXAMPLE
    Read-MtBackupDelta -Entry (Get-MtBackupCatalogue -Type entra/group)

    Returns the members and owners of every group, and the delta link for the next run.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The catalogue entry, with source.delta.
        [Parameter(Mandatory)]
        [object] $Entry,

        # The request of a delta link (Test-MtBackupDeltaLink): read the changes since that link.
        [Parameter()]
        [hashtable] $Link,

        # Ask only for a delta link ($deltatoken=latest), with no objects. For a full read of an entry that needs no
        # relationship from the delta query.
        [Parameter()]
        [switch] $Latest
    )

    $source = $Entry.source
    $delta = $source.delta
    if (-not $delta) { throw "The backup catalogue entry $($Entry.type) has no delta query." }
    $apiVersion = if ($source.apiVersion) { [string]$source.apiVersion } else { 'v1.0' }
    [string[]] $relationships = @($delta.select | Where-Object { $_ })

    $request = @{ ApiVersion = $apiVersion; OutputType = 'Json' }
    if ($Link) {
        # The token holds the query of the read that issued it ($select included), so nothing else is sent.
        $request.RelativeUri = [string]$Link.RelativeUri
        $request.QueryParameters = $Link.QueryParameters
    } else {
        $request.RelativeUri = '{0}/delta' -f ([string]$source.path).Trim('/')
        $request.Select = if ($delta.incremental -eq $true) { [string[]](@($source.select | Where-Object { $_ }) + $relationships | Select-Object -Unique) } else { $relationships }
        if ($Latest) { $request.QueryParameters = @{ '$deltatoken' = 'latest' } }
    }

    $deltaLink = $null
    $items = @(Invoke-MtGraphRequest @request -DeltaLink ([ref] $deltaLink))

    $changes = [ordered]@{}
    $count = 0
    foreach ($item in $items) {
        if ([string]::IsNullOrWhiteSpace($item)) { continue }
        $node = [System.Text.Json.Nodes.JsonNode]::Parse($item)
        if ($node -isnot [System.Text.Json.Nodes.JsonObject]) { continue }
        $idNode = $node['id']
        if ($idNode -isnot [System.Text.Json.Nodes.JsonValue] -or $idNode.GetValueKind() -ne [System.Text.Json.JsonValueKind]::String) { continue }
        $id = $idNode.GetValue[string]()
        if ([string]::IsNullOrEmpty($id)) { continue }
        $count++

        $change = $changes[$id]
        if ($null -eq $change) {
            $change = [pscustomobject]@{ Removed = $false; Children = @{} }
            $changes[$id] = $change
        }
        $removedNode = $null
        if ($node.TryGetPropertyValue('@removed', [ref] $removedNode)) {
            # Deleted (or out of scope): what came before for it no longer counts. A later entry brings it back.
            $change.Removed = $true
            $change.Children = @{}
            continue
        }
        $change.Removed = $false

        foreach ($relationship in $relationships) {
            $valueNode = $null
            if (-not $node.TryGetPropertyValue("$relationship@delta", [ref] $valueNode) -or $null -eq $valueNode) { continue }
            $set = $change.Children[$relationship]
            if ($null -eq $set) {
                $set = [pscustomobject]@{
                    Add    = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
                    Remove = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
                }
                $change.Children[$relationship] = $set
            }
            # A collection (members, owners) is an array of entries; a single relationship (manager) is one entry.
            # Built as a list, not from an if expression, which would unroll the one JSON object into its properties.
            $entries = [System.Collections.Generic.List[System.Text.Json.Nodes.JsonNode]]::new()
            if ($valueNode -is [System.Text.Json.Nodes.JsonArray]) { foreach ($element in $valueNode) { $entries.Add($element) } } else { $entries.Add($valueNode) }
            foreach ($entryNode in $entries) {
                if ($entryNode -isnot [System.Text.Json.Nodes.JsonObject]) { continue }
                $memberId = $entryNode['id']
                if ($memberId -isnot [System.Text.Json.Nodes.JsonValue] -or $memberId.GetValueKind() -ne [System.Text.Json.JsonValueKind]::String) { continue }
                $memberText = $memberId.GetValue[string]()
                if ([string]::IsNullOrEmpty($memberText)) { continue }
                $memberRemoved = $null
                if ($entryNode.TryGetPropertyValue('@removed', [ref] $memberRemoved)) {
                    $null = $set.Add.Remove($memberText)
                    $null = $set.Remove.Add($memberText)
                } else {
                    $null = $set.Remove.Remove($memberText)
                    $null = $set.Add.Add($memberText)
                }
            }
        }
    }

    return [pscustomobject]@{
        Changes   = $changes
        DeltaLink = $deltaLink
        Items     = $count
    }
}
