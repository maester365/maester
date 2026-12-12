function Get-MtSocLogVolumeMetric {
    <#
    .SYNOPSIS
    Queries Microsoft Sentinel Log Analytics for 14-day week-over-week log ingestion volume and record estimates.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string] $WorkspaceId
    )

    $kql = @"
Usage
| where TimeGenerated >= ago(14d) and IsBillable == true
| extend Period = iff(TimeGenerated >= ago(7d), 'ThisWeek', 'LastWeek')
| summarize GB = round(sum(Quantity) / 1000.0, 3), Entries = count() by Period, DataType
| summarize
    ThisWeekGB = round(sumif(GB, Period == 'ThisWeek'), 3),
    LastWeekGB = round(sumif(GB, Period == 'LastWeek'), 3),
    ThisWeekEntries = sumif(Entries, Period == 'ThisWeek'),
    LastWeekEntries = sumif(Entries, Period == 'LastWeek')
    by DataType
| order by ThisWeekGB desc
"@

    $rows = @(Invoke-MtSocLogAnalyticsQuery -WorkspaceId $WorkspaceId -Query $kql -Timespan 'P14D')

    $thisWeekTotal = 0.0
    $lastWeekTotal = 0.0
    $thisWeekEntries = 0L
    $lastWeekEntries = 0L
    $tables = [System.Collections.Generic.List[pscustomobject]]::new()

    foreach ($r in $rows) {
        $tw = if ($null -ne $r.ThisWeekGB) { [double]$r.ThisWeekGB } else { 0.0 }
        $lw = if ($null -ne $r.LastWeekGB) { [double]$r.LastWeekGB } else { 0.0 }
        $twE = if ($null -ne $r.ThisWeekEntries) { [long]$r.ThisWeekEntries } else { 0L }
        $lwE = if ($null -ne $r.LastWeekEntries) { [long]$r.LastWeekEntries } else { 0L }

        $thisWeekTotal += $tw
        $lastWeekTotal += $lw
        $thisWeekEntries += $twE
        $lastWeekEntries += $lwE

        $deltaPct = if ($lw -gt 0) { [math]::Round((($tw - $lw) / $lw) * 100.0, 1) } elseif ($tw -gt 0) { 100.0 } else { 0.0 }
        $tables.Add([pscustomobject]@{
                DataType        = [string]$r.DataType
                ThisWeekGB      = [math]::Round($tw, 2)
                LastWeekGB      = [math]::Round($lw, 2)
                DeltaPct        = $deltaPct
                ThisWeekEntries = $twE
                LastWeekEntries = $lwE
            })
    }

    $totalDeltaPct = if ($lastWeekTotal -gt 0) {
        [math]::Round((($thisWeekTotal - $lastWeekTotal) / $lastWeekTotal) * 100.0, 1)
    } elseif ($thisWeekTotal -gt 0) {
        100.0
    } else {
        0.0
    }

    return [pscustomobject]@{
        ThisWeekGB      = [math]::Round($thisWeekTotal, 2)
        LastWeekGB      = [math]::Round($lastWeekTotal, 2)
        DeltaPct        = $totalDeltaPct
        ThisWeekEntries = $thisWeekEntries
        LastWeekEntries = $lastWeekEntries
        TableCount      = $tables.Count
        Tables          = $tables.ToArray()
    }
}
