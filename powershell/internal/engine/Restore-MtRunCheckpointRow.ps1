function Restore-MtRunCheckpointRow {
    <#
    .SYNOPSIS
    Internal: Returns the saved result of a test from the checkpoint of the run, or nothing when the test has to run.

    .DESCRIPTION
    Puts back the addresses the test read too (Save-MtRunCheckpointRow). Its facts of affected objects and its
    attachments go to -PendingFact, because their order counts (Restore-MtRunCheckpointFact).

    .EXAMPLE
    Restore-MtRunCheckpointRow -Checkpoint $checkpoint -Id 'MT.1001' -Hash $hash -PendingFact $pendingFacts -Before $workItems.Count

    Returns the row that MT.1001 got before the run stopped.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        # From Open-MtCheckpoint.
        [Parameter(Mandatory)]
        [hashtable] $Checkpoint,

        # The ID of the test or the family instance.
        [Parameter(Mandatory)]
        [string] $Id,

        # From Get-MtTestCheckpointHash. A result saved with another hash is not used.
        [Parameter(Mandatory)]
        [string] $Hash,

        # Gets the facts and attachments the test recorded, with Before: how many tests to run come before it.
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.Queue[object]] $PendingFact,

        # How many tests to run come before this one.
        [Parameter(Mandatory)]
        [int] $Before
    )

    $item = $null
    if (-not $Checkpoint.Items.TryGetValue($Id, [ref] $item) -or [string]$item.Hash -cne $Hash -or -not $item.Row) { return }

    $__MtSession.NativeReturnValue[$Id] = [string]$item.ReturnKind
    if ($item.Facts -or $item.Attachments) { $PendingFact.Enqueue([pscustomobject]@{ Before = $Before; Facts = $item.Facts; Attachments = $item.Attachments }) }
    foreach ($name in 'Graph', 'GitHub') {
        foreach ($key in @($item["${name}Keys"])) { if ($key) { $null = $__MtSession.ContinuedCacheKey[$name].Add([string]$key) } }
    }
    $item.Row
}
