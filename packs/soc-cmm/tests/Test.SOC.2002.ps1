function Test-MtSocWeeklyAlertAndIncidentMetrics {
    <#
    .SYNOPSIS
    Tracks SOC alerts, incidents, open backlog, False Positive Rate, MTTA, and MTTR week over week.

    .DESCRIPTION
    Queries SecurityAlert and SecurityIncident over the past 14 days (ThisWeek vs LastWeek), renders a
    week-over-week operational KPI table, persists weekly history when SocCmm.HistoryPath is set, and
    evaluates False Positive Rate and High-severity MTTA against configured SOC-CMM SLA thresholds.
    #>
    [MaesterTest(
        Id                 = 'SOC.2002',
        Title              = 'SOC weekly alert volume, false positive rate, and triage MTTA/MTTR meet operational targets.',
        Product            = 'azure',
        RelatedProduct     = 'defender',
        Feature            = 'sentinel',
        Area               = 'logging-and-detection',
        ResourceType       = 'Tenant',
        Severity           = 'Medium',
        UserImpact         = 'Low',
        ImplementationCost = 'Medium',
        Mitre              = 'None',
        Control            = 'nist-800-53-r5:IR-4',
        Service            = 'Azure',
        Permission         = 'Azure:Role:Log Analytics Reader',
        Tag                = ('SOC-CMM', 'SOC-CMM-Services', 'WeeklyMetrics'),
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

    $maxFpr = [int](Get-MtSetting -Name 'SocCmm.MaxFalsePositivePct' -Default 35)
    $maxHighMtta = [int](Get-MtSetting -Name 'SocCmm.MaxHighSeverityMttaMinutes' -Default 30)

    $metrics = Get-MtSocAlertMetric -WorkspaceId $workspace.WorkspaceId
    $history = @(Update-MtSocMetricsHistory -AlertMetrics $metrics)

    $tw = $metrics.ThisWeek
    $lw = $metrics.LastWeek

    $fprBreach = $tw.ClosedIncidents -gt 0 -and $tw.FalsePositivePct -gt $maxFpr
    $mttaBreach = $tw.HighIncidents -gt 0 -and $tw.HighMedianMttaMinutes -gt $maxHighMtta
    $passed = (-not $fprBreach) -and (-not $mttaBreach)

    $aSign = if ($metrics.AlertDeltaPct -gt 0) { '+' } else { '' }
    $iSign = if ($metrics.IncidentDeltaPct -gt 0) { '+' } else { '' }

    $md = [System.Collections.Generic.List[string]]::new()
    $md.Add('| SOC Operational Metric | Last Week (7d) | This Week (7d) | WoW Delta / Target |')
    $md.Add('| --- | ---: | ---: | ---: |')
    $md.Add("| Total security alerts | $($lw.TotalAlerts) | **$($tw.TotalAlerts)** | $aSign$($metrics.AlertDeltaPct)% |")
    $md.Add("| High-severity alerts | $($lw.HighAlerts) | **$($tw.HighAlerts)** | - |")
    $md.Add("| Total incidents created | $($lw.TotalIncidents) | **$($tw.TotalIncidents)** | $iSign$($metrics.IncidentDeltaPct)% |")
    $md.Add("| Incidents closed | $($lw.ClosedIncidents) | **$($tw.ClosedIncidents)** | - |")
    $md.Add("| Open incident backlog (7d cohort) | $($lw.OpenBacklog) | **$($tw.OpenBacklog)** | - |")
    $md.Add("| True / Benign / False Positives | $($lw.TruePositives) / $($lw.BenignPositives) / $($lw.FalsePositives) | **$($tw.TruePositives) / $($tw.BenignPositives) / $($tw.FalsePositives)** | - |")
    $md.Add("| False Positive Rate (FPR) | $($lw.FalsePositivePct)% | **$($tw.FalsePositivePct)%** | Target <= $($maxFpr)% |")
    $md.Add("| Median MTTA (all incidents) | $($lw.MedianMttaMinutes) min | **$($tw.MedianMttaMinutes) min** | - |")
    $md.Add("| Median MTTA (High severity) | $($lw.HighMedianMttaMinutes) min | **$($tw.HighMedianMttaMinutes) min** | Target <= $($maxHighMtta) min |")
    $md.Add("| Median MTTR (closed incidents) | $($lw.MedianMttrMinutes) min | **$($tw.MedianMttrMinutes) min** | - |")

    if ($history.Count -gt 1) {
        $md.Add('')
        $md.Add('#### Historical weekly SOC alert & incident trend')
        $md.Add('')
        $md.Add('| ISO Week | Alerts | Incidents | Closed | Backlog | FPR | Median MTTA | Median MTTR |')
        $md.Add('| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |')
        foreach ($h in $history) {
            if ($h.alerts) {
                $md.Add("| $($h.week) | $($h.alerts.totalAlerts) | $($h.alerts.totalIncidents) | $($h.alerts.closedIncidents) | $($h.alerts.openBacklog) | $($h.alerts.falsePositivePct)% | $($h.alerts.medianMttaMinutes)m | $($h.alerts.medianMttrMinutes)m |")
            }
        }
    }

    if ($passed) {
        Add-MtTestResultDetail -Result ("Well done. The SOC processed **$($tw.TotalAlerts)** alert(s) and **$($tw.TotalIncidents)** incident(s) this week with **$($tw.FalsePositivePct)%** FPR and **$($tw.HighMedianMttaMinutes) min** High-severity MTTA.`n`n" + ($md -join "`n"))
    } else {
        $reasons = @()
        if ($fprBreach) { $reasons += "False Positive Rate ($($tw.FalsePositivePct)%) exceeds target ($($maxFpr)%)" }
        if ($mttaBreach) { $reasons += "High-severity median MTTA ($($tw.HighMedianMttaMinutes) min) exceeds target ($($maxHighMtta) min)" }
        Add-MtTestResultDetail -Result ("SOC weekly operational targets missed: $($reasons -join '; ').`n`n" + ($md -join "`n"))
    }

    return $passed
}
