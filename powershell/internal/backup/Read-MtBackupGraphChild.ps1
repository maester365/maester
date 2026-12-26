function Read-MtBackupGraphChild {
    <#
    .SYNOPSIS
    Internal: Reads one catalogue child (such as assignments) for every parent object of a type.

    .DESCRIPTION
    Invoke-MtGraphRequest sends an array of uris to Graph twenty to a batch, pages each response and caches each
    request on its own, but returns one flat list, and the entries of a child (an assignment, a member) do not always
    say which parent they belong to. So the uris are sent in chunks of twenty to fill the session cache, then each
    uri is read on its own, which is answered from the cache: one round trip per twenty parents, and every result
    matched to its parent without guessing.

    A batch stops at the first request that fails, after it has cached the others in its chunk. The read of each uri
    on its own then gives the error of that uri alone, so one parent's failure never hides its siblings' children.

    The reads use -OutputType Json, so each entry is the JSON text Graph sent and nothing in it is reinterpreted.

    Returns a hashtable: parent key -> @{ Value; Error }. Value is the child's value as it is stored, a
    System.Text.Json node (an object for a single child, an array otherwise, the sorted ids for an ids child); Error is the Get-MtBackupGraphError result of
    a read that failed and was not in ignoreErrors, or $null. A read that failed with an error in ignoreErrors gets
    the empty value ($null for a single child, an empty array otherwise).

    .EXAMPLE
    Read-MtBackupGraphChild -Child $entry.children[0] -ParentKey $ids -DefaultApiVersion beta

    Returns the assignments of each device configuration, by its id.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        # The catalogue child: property, path ({id} = the parent's key), apiVersion, select, expand, top, single, ids, ignoreErrors.
        [Parameter(Mandatory)]
        [object] $Child,

        # The keys of the parents.
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [AllowEmptyString()]
        [string[]] $ParentKey,

        # The API version used when the child names none: the parent's.
        [Parameter()]
        [string] $DefaultApiVersion = 'v1.0'
    )

    $result = @{}
    if ($ParentKey.Count -eq 0) { return $result }

    $apiVersion = if ($Child.apiVersion) { [string]$Child.apiVersion } else { $DefaultApiVersion }
    # Json, for the batch that fills the cache too: responses are cached per output type.
    $request = @{ ApiVersion = $apiVersion; OutputType = 'Json' }
    if ($Child.select) { $request.Select = [string[]]@($Child.select) }
    # The page size of a large relationship, such as a group's members. A response with more pages is followed when
    # each uri is read on its own below (the batch caches the first page).
    $query = @{}
    if ($Child.top) { $query['$top'] = [string]$Child.top }
    # A relationship read with the object, such as a user's manager when a changed user is read again by its id.
    if ($Child.expand) { $query['$expand'] = (@($Child.expand) -join ',') }
    if ($query.Count) { $request.QueryParameters = $query }

    $uriByKey = [ordered]@{}
    foreach ($key in $ParentKey) {
        $uriByKey[$key] = ([string]$Child.path).Replace('{id}', [uri]::EscapeDataString($key)).TrimStart('/')
    }
    $uris = [string[]]@($uriByKey.Values)

    # Fill the cache, twenty to a batch. A chunk of one is read on its own below anyway.
    $batchSize = 20
    for ($i = 0; $i -lt $uris.Count; $i += $batchSize) {
        $chunk = [string[]]@($uris[$i..([Math]::Min($i + $batchSize, $uris.Count) - 1)])
        if ($chunk.Count -lt 2) { continue }
        try {
            $null = Invoke-MtGraphRequest -RelativeUri $chunk @request
        } catch {
            Write-Verbose "Backup: a batch of $($Child.property) reads failed ($($_.Exception.Message)). Each is read on its own."
        }
    }

    foreach ($key in $uriByKey.Keys) {
        $entry = @{ Value = $null; Error = $null }
        try {
            $items = @(Invoke-MtGraphRequest -RelativeUri $uriByKey[$key] @request)
            $items = @($items | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            if ($Child.ids) {
                # An entry is an object with an id, or (for a collection of references) the id itself.
                $idList = [System.Collections.Generic.List[string]]::new()
                foreach ($item in $items) {
                    $itemNode = ConvertTo-MtBackupNode -Json $item
                    # Assigned, not piped: a JSON object or array is enumerable and an if expression would unroll it.
                    $idNode = $itemNode
                    if ($itemNode -is [System.Text.Json.Nodes.JsonObject]) { $idNode = $itemNode['id'] }
                    if ($idNode -is [System.Text.Json.Nodes.JsonValue] -and $idNode.GetValueKind() -eq [System.Text.Json.JsonValueKind]::String) {
                        $id = $idNode.GetValue[string]()
                        if ($id) { $idList.Add($id) }
                    }
                }
                [string[]] $ids = $idList.ToArray()
                [System.Array]::Sort($ids, [System.StringComparer]::Ordinal)
                $idArray = [System.Text.Json.Nodes.JsonArray]::new()
                foreach ($id in $ids) { $idArray.Add([System.Text.Json.Nodes.JsonValue]::Create([string]$id)) }
                $entry.Value = $idArray
            } elseif ($Child.single) {
                if ($items.Count -gt 0) { $entry.Value = ConvertTo-MtBackupNode -Json $items[0] -RemoveAnnotation }
            } else {
                $array = [System.Text.Json.Nodes.JsonArray]::new()
                foreach ($item in $items) { $array.Add((ConvertTo-MtBackupNode -Json $item -RemoveAnnotation)) }
                $entry.Value = $array
            }
        } catch {
            $errorInfo = Get-MtBackupGraphError -ErrorRecord $_
            if (Test-MtBackupIgnoredError -ErrorInfo $errorInfo -IgnoreError @($Child.ignoreErrors)) {
                Write-Verbose "Backup: $($Child.property) of '$key' is not configured ($($errorInfo.Detail))."
                if (-not $Child.single) { $entry.Value = [System.Text.Json.Nodes.JsonArray]::new() }
            } else {
                $entry.Error = $errorInfo
            }
        }
        $result[$key] = $entry
    }
    return $result
}
