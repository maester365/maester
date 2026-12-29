function Save-MtRunCheckpointRow {
    <#
    .SYNOPSIS
    Internal: Saves the result of a finished test in the checkpoint of the run.

    .DESCRIPTION
    Only a result the test reached is kept: Passed, Failed or Investigate, without an error, and with no request that
    got no answer or was refused (no connection, an expired sign-in or role, throttling). Every other test runs again
    when the run is continued. A 404 or a 400 is an answer.

    Beside the row, it keeps what the test recorded for the report: the facts of affected objects, attachments, and the
    addresses it read, which the list of affected objects is built from.

    .EXAMPLE
    Save-MtRunCheckpointRow -Checkpoint $checkpoint -Row $row -Hash $hash

    Saves the row.
    #>
    [CmdletBinding()]
    param(
        # From Open-MtCheckpoint.
        [Parameter(Mandatory)]
        [hashtable] $Checkpoint,

        # The result row of the test.
        [Parameter(Mandatory)]
        [object] $Row,

        # From Get-MtTestCheckpointHash.
        [Parameter(Mandatory)]
        [string] $Hash
    )

    $id = [string]$Row.Id
    if ($Row.Result -notin 'Passed', 'Failed', 'Investigate' -or @($Row.ErrorRecord).Count -gt 0) { return }
    $events = $__MtSession.RunEvents
    if ($events -and $events.FailedRequests -and $events.FailedRequests.Count -gt 0) { return }

    # The addresses that were not in the cache before. The body of a POST, which can follow the address, is not kept.
    if (-not $Checkpoint.CacheKeys) { $Checkpoint.CacheKeys = [System.Collections.Generic.HashSet[string]]::new() }
    $keys = [ordered]@{ Graph = @(); GitHub = @() }
    foreach ($name in 'Graph', 'GitHub') {
        $cache = $__MtSession["${name}Cache"]
        if (-not $cache -or $cache.Count -eq $Checkpoint["${name}Count"]) { continue }
        $Checkpoint["${name}Count"] = $cache.Count
        $keys[$name] = [string[]]@(foreach ($key in @($cache.Keys)) {
                $address = if ($name -eq 'Graph') { ([string]$key -split '_(?=[\{\[]|$)', 2)[0] } else { [string]$key }
                if ($Checkpoint.CacheKeys.Add("$name $address")) { $address }
            })
    }

    Add-MtCheckpointItem -Checkpoint $Checkpoint -Id $id -Value ([ordered]@{
            Hash = $Hash; Row = $Row; ReturnKind = [string]$__MtSession.NativeReturnValue[$id]
            Facts = [object[]]$Checkpoint.Facts.ToArray(); Attachments = [object[]]$Checkpoint.Attachments.ToArray()
            GraphKeys = $keys.Graph; GitHubKeys = $keys.GitHub
        })
}
