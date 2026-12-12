function Test-MtSocWeeklyLogVolume {
    <#
    .SYNOPSIS
    Tracks billable Microsoft Sentinel log volume and processed batches week over week and detects sudden drops or spikes.

    .DESCRIPTION
    Queries the Usage table over the past 14 days (ThisWeek vs LastWeek) via Log Analytics, persists a weekly
    snapshot when SocCmm.HistoryPath is configured, renders a per-table week-over-week breakdown, and fails
    if total volume drops more than SocCmm.MaxIngestionDropPct or spikes more than SocCmm.MaxIngestionSpikePct.
    #>
    [MaesterTest(
        Id                 = 'SOC.2001',
        Title              = 'SOC log ingestion and processing volume is healthy and stable week over week.',
        Product            = 'azure',
        Feature            = 'sentinel',
        Area               = 'logging-and-detection',
        ResourceType       = 'AzureResource',
        Severity           = 'Medium',
        UserImpact         = 'Low',
        ImplementationCost = 'Low',
        Mitre              = 'T1685.002',
        Control            = 'nist-800-53-r5:AU-6',
        Service            = 'Azure',
        Permission         = 'Azure:Role:Log Analytics Reader',
        Tag                = ('SOC-CMM', 'SOC-CMM-Technology', 'WeeklyMetrics'),
        Author             = 'jusso-dev'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $workspace = Get-MtSocWorkspace
    if (-not $workspace) {
        Add-MtTestResultDetail -SkippedBecause NotApplicable
        return $null
    }

    $maxDropPct = [int](Get-MtSetting -Name 'SocCmm.MaxIngestionDropPct' -Default 30)
    $maxSpikePct = [int](Get-MtSetting -Name 'SocCmm.MaxIngestionSpikePct' -Default 50)

    $metrics = Get-MtSocLogVolumeMetric -WorkspaceId $workspace.WorkspaceId
    $history = @(Update-MtSocMetricsHistory -LogMetrics $metrics)

    if ($metrics.ThisWeekGB -le 0 -and $metrics.LastWeekGB -le 0) {
        Add-MtTestResultDetail -Result 'No billable log ingestion was recorded in the Microsoft Sentinel workspace over the past 14 days.'
        return $false
    }

    $isDrop = $metrics.LastWeekGB -gt 0 -and $metrics.DeltaPct -lt (-1 * $maxDropPct)
    $isSpike = $metrics.LastWeekGB -gt 0 -and $metrics.DeltaPct -gt $maxSpikePct
    $passed = (-not $isDrop) -and (-not $isSpike) -and ($metrics.ThisWeekGB -gt 0)

    $sign = if ($metrics.DeltaPct -gt 0) { '+' } else { '' }
    $md = [System.Collections.Generic.List[string]]::new()
    $md.Add('| Metric | Last Week (7d) | This Week (7d) | WoW Delta |')
    $md.Add('| --- | ---: | ---: | ---: |')
    $md.Add("| Total billable volume (GB) | $($metrics.LastWeekGB) | **$($metrics.ThisWeekGB)** | $sign$($metrics.DeltaPct)% |")
    $md.Add("| Usage ingestion records | $($metrics.LastWeekEntries) | **$($metrics.ThisWeekEntries)** | - |")
    $md.Add("| Active billable tables | - | **$($metrics.TableCount)** | - |")

    $topTables = @($metrics.Tables | Select-Object -First 10)
    if ($topTables.Count -gt 0) {
        $md.Add('')
        $md.Add('#### Top tables by weekly volume')
        $md.Add('')
        $md.Add('| Table | Last Week (GB) | This Week (GB) | WoW Delta |')
        $md.Add('| --- | ---: | ---: | ---: |')
        foreach ($t in $topTables) {
            $tSign = if ($t.DeltaPct -gt 0) { '+' } else { '' }
            $md.Add("| ``$(Get-MtSocSafeMarkdown $t.DataType)`` | $($t.LastWeekGB) | $($t.ThisWeekGB) | $tSign$($t.DeltaPct)% |")
        }
    }

    if ($history.Count -gt 1) {
        $md.Add('')
        $md.Add('#### Historical weekly log volume')
        $md.Add('')
        $md.Add('| ISO Week | Volume (GB) | WoW Delta | Active Tables |')
        $md.Add('| --- | ---: | ---: | ---: |')
        foreach ($h in $history) {
            if ($h.logs) {
                $hSign = if ($h.logs.deltaPct -gt 0) { '+' } else { '' }
                $md.Add("| $($h.week) | $($h.logs.thisWeekGB) | $hSign$($h.logs.deltaPct)% | $($h.logs.tableCount) |")
            }
        }
    }

    if ($passed) {
        Add-MtTestResultDetail -Result ("Well done. Sentinel processed **$($metrics.ThisWeekGB) GB** of billable logs this week ($sign$($metrics.DeltaPct)% week over week), within the -$($maxDropPct)% / +$($maxSpikePct)% stability band.`n`n" + ($md -join "`n"))
    } elseif ($isDrop) {
        Add-MtTestResultDetail -Result ("Sentinel log ingestion dropped **$($metrics.DeltaPct)%** week over week (from **$($metrics.LastWeekGB) GB** to **$($metrics.ThisWeekGB) GB**), exceeding the -$($maxDropPct)% outage threshold. Investigate stalled collectors or Data Collection Rules.`n`n" + ($md -join "`n"))
    } else {
        Add-MtTestResultDetail -Result ("Sentinel log ingestion spiked **+$($metrics.DeltaPct)%** week over week (from **$($metrics.LastWeekGB) GB** to **$($metrics.ThisWeekGB) GB**), exceeding the +$($maxSpikePct)% anomaly threshold. Review noisy log sources or ingestion cost spikes.`n`n" + ($md -join "`n"))
    }

    return $passed
}
