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

    Returns a hashtable: parent key -> @{ Value; Error }. Value is the child's value as it is stored (an object for a
    single child, an array otherwise, the sorted ids for an ids child); Error is the Get-MtBackupGraphError result of
    a read that failed and was not in ignoreErrors, or $null. A read that failed with an error in ignoreErrors gets
    the empty value ($null for a single child, an empty array otherwise).

    .EXAMPLE
    Read-MtBackupGraphChild -Child $entry.children[0] -ParentKey $ids -DefaultApiVersion beta

    Returns the assignments of each device configuration, by its id.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        # The catalogue child: property, path ({id} = the parent's key), apiVersion, select, single, ids, ignoreErrors.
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
    $request = @{ ApiVersion = $apiVersion }
    if ($Child.select) { $request.Select = [string[]]@($Child.select) }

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
            if ($Child.ids) {
                [string[]] $ids = @($items | ForEach-Object { if ($_ -is [string]) { $_ } else { $_.id } } | Where-Object { $_ } | ForEach-Object { [string]$_ })
                [System.Array]::Sort($ids, [System.StringComparer]::Ordinal)
                $entry.Value = $ids
            } elseif ($Child.single) {
                $entry.Value = if ($items.Count -gt 0) { ConvertTo-MtBackupValue -InputObject $items[0] -RemoveAnnotation } else { $null }
            } else {
                $entry.Value = [object[]]@($items | ForEach-Object { ConvertTo-MtBackupValue -InputObject $_ -RemoveAnnotation })
            }
        } catch {
            $errorInfo = Get-MtBackupGraphError -ErrorRecord $_
            if (Test-MtBackupIgnoredError -ErrorInfo $errorInfo -IgnoreError @($Child.ignoreErrors)) {
                Write-Verbose "Backup: $($Child.property) of '$key' is not configured ($($errorInfo.Detail))."
                $entry.Value = if ($Child.single) { $null } else { , [object[]]@() }
            } else {
                $entry.Error = $errorInfo
            }
        }
        $result[$key] = $entry
    }
    return $result
}
