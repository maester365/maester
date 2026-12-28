function Restore-MtRunCheckpointRow {
    <#
    .SYNOPSIS
    Internal: Returns the saved result of a test from the checkpoint of the run, or nothing when the test has to run.

    .DESCRIPTION
    Puts back what the test recorded for the report too: the facts of affected objects, its attachments and the
    addresses it read (Save-MtRunCheckpointRow).

    .EXAMPLE
    Restore-MtRunCheckpointRow -Checkpoint $checkpoint -Id 'MT.1001' -Hash $hash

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
        [string] $Hash
    )

    $item = $null
    if (-not $Checkpoint.Items.TryGetValue($Id, [ref] $item) -or [string]$item.Hash -cne $Hash -or -not $item.Row) { return }

    $__MtSession.NativeReturnValue[$Id] = [string]$item.ReturnKind
    foreach ($fact in @($item.Facts)) {
        if (-not $fact) { continue }
        if ($null -eq $__MtSession.AffectedObjectFacts) {
            $__MtSession.AffectedObjectFacts = [System.Collections.Generic.Dictionary[string, System.Collections.Generic.List[object]]]::new([System.StringComparer]::OrdinalIgnoreCase)
        }
        $list = $null
        if (-not $__MtSession.AffectedObjectFacts.TryGetValue([string]$fact.Object, [ref] $list)) {
            $list = [System.Collections.Generic.List[object]]::new()
            $__MtSession.AffectedObjectFacts[[string]$fact.Object] = $list
        }
        # Two tests can record the same fact: the later one replaces it, as Add-MtAffectedObjectFact does.
        $record = $fact.Record
        $index = -1
        for ($i = 0; $i -lt $list.Count; $i++) {
            if ($list[$i].Source -eq $record.Source -and $list[$i].Key -ceq $record.Key -and ($record.Key -or $list[$i].Name -eq $record.Name)) { $index = $i; break }
        }
        if ($index -ge 0) { $list[$index] = $record } else { $list.Add($record) }
    }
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
