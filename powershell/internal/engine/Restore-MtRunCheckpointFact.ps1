function Restore-MtRunCheckpointFact {
    <#
    .SYNOPSIS
    Internal: Puts back the facts of affected objects and the attachments that a saved test recorded.

    .DESCRIPTION
    Two tests can record the same fact or attachment, and the later one replaces it, as Add-MtAffectedObjectFact and
    Add-MtReportAttachment do. The report
    lists attachments in the order they were added. So this is
    called at the place the saved test has in the run, not when its result is read (Invoke-MtNativePlan).

    .EXAMPLE
    Restore-MtRunCheckpointFact -Fact $item.Facts -Attachment $item.Attachments

    Adds the facts and the attachments to the report.
    #>
    [CmdletBinding()]
    param(
        # The facts, from Save-MtRunCheckpointRow.
        [Parameter(Mandatory)]
        [AllowNull()]
        [AllowEmptyCollection()]
        [object[]] $Fact,

        # The attachments, from Save-MtRunCheckpointRow.
        [Parameter()]
        [AllowNull()]
        [AllowEmptyCollection()]
        [object[]] $Attachment
    )

    foreach ($item in $Attachment) {
        if (-not $item) { continue }
        if (-not $__MtSession.ReportAttachments) { $__MtSession.ReportAttachments = [System.Collections.Generic.List[object]]::new() }
        foreach ($earlier in @($__MtSession.ReportAttachments | Where-Object { $_.Name -eq $item.Name -and $_.TestId -eq $item.TestId })) { $null = $__MtSession.ReportAttachments.Remove($earlier) }
        $__MtSession.ReportAttachments.Add($item)
    }

    foreach ($item in $Fact) {
        if (-not $item) { continue }
        if ($null -eq $__MtSession.AffectedObjectFacts) {
            $__MtSession.AffectedObjectFacts = [System.Collections.Generic.Dictionary[string, System.Collections.Generic.List[object]]]::new([System.StringComparer]::OrdinalIgnoreCase)
        }
        $list = $null
        if (-not $__MtSession.AffectedObjectFacts.TryGetValue([string]$item.Object, [ref] $list)) {
            $list = [System.Collections.Generic.List[object]]::new()
            $__MtSession.AffectedObjectFacts[[string]$item.Object] = $list
        }
        $record = $item.Record
        $index = -1
        for ($i = 0; $i -lt $list.Count; $i++) {
            if ($list[$i].Source -eq $record.Source -and $list[$i].Key -ceq $record.Key -and ($record.Key -or $list[$i].Name -eq $record.Name)) { $index = $i; break }
        }
        if ($index -ge 0) { $list[$index] = $record } else { $list.Add($record) }
    }
}
