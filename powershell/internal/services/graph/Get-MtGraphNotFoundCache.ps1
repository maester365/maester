function Get-MtGraphNotFoundCache {
    <#
    .SYNOPSIS
    Internal: Returns the Graph requests that were answered with 404 (Not Found) in this session.

    .DESCRIPTION
    A run reports on one snapshot of the tenant, so an object that was missing once is missing for the whole
    run. Invoke-MtGraphRequest remembers each GET request that Graph answered with 404, by the cache key of the
    request, and answers the next request for it without a call to Graph.

    The entries are kept apart from $__MtSession.GraphCache because the report reads every value in that cache
    as a Graph response. They belong to the Graph cache they were recorded with: when that cache is replaced,
    as Clear-MtGraphCache does, the entries are dropped with it.

    The value of an entry is the ErrorRecord to throw for a single request.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()

    $state = $__MtSession.GraphNotFoundCache
    if (-not $state -or -not [object]::ReferenceEquals($state.Owner, $__MtSession.GraphCache)) {
        $state = @{ Owner = $__MtSession.GraphCache; Entries = @{} }
        $__MtSession.GraphNotFoundCache = $state
    }
    return $state.Entries
}
