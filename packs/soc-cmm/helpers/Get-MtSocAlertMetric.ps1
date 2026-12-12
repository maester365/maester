function ConvertTo-MtSocAlertPeriodMetric {
    <#
    .SYNOPSIS
    Normalizes a single 7-day alert and incident summary row with derived FPR, hygiene, and automation rates.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()]
        [AllowNull()]
        [pscustomobject] $Row,

        [Parameter(Mandatory)]
        [string] $PeriodName
    )

    if (-not $Row) {
        return [pscustomobject]@{
            Period                = $PeriodName
            TotalAlerts           = 0
            HighAlerts            = 0
            TotalIncidents        = 0
            HighIncidents         = 0
            ClosedIncidents       = 0
            OpenBacklog           = 0
            TruePositives         = 0
            BenignPositives       = 0
            FalsePositives        = 0
            ClassifiedClosed      = 0
            OwnedIncidents        = 0
            AutomatedIncidents    = 0
            MedianMttaMinutes     = 0.0
            HighMedianMttaMinutes = 0.0
            MedianMttrMinutes     = 0.0
            FalsePositivePct      = 0.0
            ClassifiedPct         = 100.0
            OwnedPct              = 100.0
            AutomationRatePct     = 0.0
        }
    }

    $closed = [int]$Row.ClosedIncidents
    $totalInc = [int]$Row.TotalIncidents
    $fp = [int]$Row.FalsePositives
    $classified = [int]$Row.ClassifiedClosed
    $owned = [int]$Row.OwnedIncidents
    $auto = [int]$Row.AutomatedIncidents

    return [pscustomobject]@{
        Period                = $PeriodName
        TotalAlerts           = [int]$Row.TotalAlerts
        HighAlerts            = [int]$Row.HighAlerts
        TotalIncidents        = $totalInc
        HighIncidents         = [int]$Row.HighIncidents
        ClosedIncidents       = $closed
        OpenBacklog           = [int]$Row.OpenBacklog
        TruePositives         = [int]$Row.TruePositives
        BenignPositives       = [int]$Row.BenignPositives
        FalsePositives        = $fp
        ClassifiedClosed      = $classified
        OwnedIncidents        = $owned
        AutomatedIncidents    = $auto
        MedianMttaMinutes     = [math]::Round([double]$Row.MedianMttaMinutes, 1)
        HighMedianMttaMinutes = [math]::Round([double]$Row.HighMedianMttaMinutes, 1)
        MedianMttrMinutes     = [math]::Round([double]$Row.MedianMttrMinutes, 1)
        FalsePositivePct      = if ($closed -gt 0) { [math]::Round(($fp * 100.0) / $closed, 1) } else { 0.0 }
        ClassifiedPct         = if ($closed -gt 0) { [math]::Round(($classified * 100.0) / $closed, 1) } else { 100.0 }
        OwnedPct              = if ($totalInc -gt 0) { [math]::Round(($owned * 100.0) / $totalInc, 1) } else { 100.0 }
        AutomationRatePct     = if ($totalInc -gt 0) { [math]::Round(($auto * 100.0) / $totalInc, 1) } else { 0.0 }
    }
}

function Get-MtSocAlertMetric {
    <#
    .SYNOPSIS
    Queries Microsoft Sentinel Log Analytics for 14-day week-over-week alert, incident, FPR, MTTA, MTTR, and automation metrics.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string] $WorkspaceId
    )

    $kql = @"
let alerts = SecurityAlert
| where TimeGenerated >= ago(14d)
| summarize arg_max(TimeGenerated, *) by SystemAlertId
| extend Period = iff(TimeGenerated >= ago(7d), 'ThisWeek', 'LastWeek')
| summarize
    TotalAlerts = count(),
    HighAlerts = countif(AlertSeverity =~ 'High')
    by Period;
let incidents = SecurityIncident
| where CreatedTime >= ago(14d)
| summarize arg_max(TimeGenerated, *) by IncidentNumber
| extend Period = iff(CreatedTime >= ago(7d), 'ThisWeek', 'LastWeek')
| extend
    MttaMinutes = iff(isnotnull(FirstModifiedTime) and FirstModifiedTime >= CreatedTime, datetime_diff('minute', FirstModifiedTime, CreatedTime), long(null)),
    MttrMinutes = iff(Status =~ 'Closed' and isnotnull(ClosedTime) and ClosedTime >= CreatedTime, datetime_diff('minute', ClosedTime, CreatedTime), long(null)),
    IsClassified = isnotempty(Classification) and Classification !~ 'Undetermined',
    HasOwner = isnotempty(tostring(Owner.assignedTo)) or isnotempty(tostring(Owner.userPrincipalName)),
    IsAutomated = ModifiedBy has_any ('Automation', 'Playbook', 'LogicApp', 'Sentinel Automation')
| summarize
    TotalIncidents = count(),
    HighIncidents = countif(Severity =~ 'High'),
    ClosedIncidents = countif(Status =~ 'Closed'),
    OpenBacklog = countif(Status !~ 'Closed'),
    TruePositives = countif(Classification =~ 'TruePositive'),
    BenignPositives = countif(Classification =~ 'BenignPositive'),
    FalsePositives = countif(Classification =~ 'FalsePositive'),
    ClassifiedClosed = countif(Status =~ 'Closed' and IsClassified),
    OwnedIncidents = countif(HasOwner),
    AutomatedIncidents = countif(IsAutomated),
    MedianMttaMinutes = round(percentile(MttaMinutes, 50), 1),
    HighMedianMttaMinutes = round(percentileif(MttaMinutes, 50, Severity =~ 'High'), 1),
    MedianMttrMinutes = round(percentile(MttrMinutes, 50), 1)
    by Period;
alerts
| join kind=fullouter incidents on Period
| extend Period = coalesce(Period, Period1)
| project
    Period,
    TotalAlerts = coalesce(TotalAlerts, 0),
    HighAlerts = coalesce(HighAlerts, 0),
    TotalIncidents = coalesce(TotalIncidents, 0),
    HighIncidents = coalesce(HighIncidents, 0),
    ClosedIncidents = coalesce(ClosedIncidents, 0),
    OpenBacklog = coalesce(OpenBacklog, 0),
    TruePositives = coalesce(TruePositives, 0),
    BenignPositives = coalesce(BenignPositives, 0),
    FalsePositives = coalesce(FalsePositives, 0),
    ClassifiedClosed = coalesce(ClassifiedClosed, 0),
    OwnedIncidents = coalesce(OwnedIncidents, 0),
    AutomatedIncidents = coalesce(AutomatedIncidents, 0),
    MedianMttaMinutes = coalesce(MedianMttaMinutes, 0.0),
    HighMedianMttaMinutes = coalesce(HighMedianMttaMinutes, 0.0),
    MedianMttrMinutes = coalesce(MedianMttrMinutes, 0.0)
"@

    $rows = @(Invoke-MtSocLogAnalyticsQuery -WorkspaceId $WorkspaceId -Query $kql -Timespan 'P14D')

    $thisWeekRow = $rows | Where-Object { $_.Period -eq 'ThisWeek' } | Select-Object -First 1
    $lastWeekRow = $rows | Where-Object { $_.Period -eq 'LastWeek' } | Select-Object -First 1

    $thisWeek = ConvertTo-MtSocAlertPeriodMetric -Row $thisWeekRow -PeriodName 'ThisWeek'
    $lastWeek = ConvertTo-MtSocAlertPeriodMetric -Row $lastWeekRow -PeriodName 'LastWeek'

    $alertDeltaPct = if ($lastWeek.TotalAlerts -gt 0) {
        [math]::Round((($thisWeek.TotalAlerts - $lastWeek.TotalAlerts) * 100.0) / $lastWeek.TotalAlerts, 1)
    } elseif ($thisWeek.TotalAlerts -gt 0) {
        100.0
    } else {
        0.0
    }

    $incidentDeltaPct = if ($lastWeek.TotalIncidents -gt 0) {
        [math]::Round((($thisWeek.TotalIncidents - $lastWeek.TotalIncidents) * 100.0) / $lastWeek.TotalIncidents, 1)
    } elseif ($thisWeek.TotalIncidents -gt 0) {
        100.0
    } else {
        0.0
    }

    return [pscustomobject]@{
        ThisWeek         = $thisWeek
        LastWeek         = $lastWeek
        AlertDeltaPct    = $alertDeltaPct
        IncidentDeltaPct = $incidentDeltaPct
    }
}
