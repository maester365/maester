function Restore-MtRunCheckpointRow {
    <#
    .SYNOPSIS
    Internal: Returns the saved result of a test from the checkpoint of the run, or nothing when the test has to run.

    .DESCRIPTION
    Puts back what the test recorded for the report too: its attachments and the addresses it read
    (Save-MtRunCheckpointRow). The facts of affected objects go to -PendingFact, because their order counts
    (Restore-MtRunCheckpointFact).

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

        # Gets the facts the test recorded, with Before: how many tests to run come before it.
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
    if ($item.Facts) { $PendingFact.Enqueue([pscustomobject]@{ Before = $Before; Facts = $item.Facts }) }
    foreach ($attachment in @($item.Attachments)) {
        if (-not $attachment) { continue }
        if (-not $__MtSession.ReportAttachments) { $__MtSession.ReportAttachments = [System.Collections.Generic.List[object]]::new() }
        $__MtSession.ReportAttachments.Add($attachment)
    }
    foreach ($name in 'Graph', 'GitHub') {
        foreach ($key in @($item["${name}Keys"])) { if ($key) { $null = $__MtSession.ContinuedCacheKey[$name].Add([string]$key) } }
    }
    $item.Row
}
