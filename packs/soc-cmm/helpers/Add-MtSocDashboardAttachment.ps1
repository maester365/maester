function Add-MtSocDashboardAttachment {
    <#
    .SYNOPSIS
    Generates and attaches a self-contained HTML SOC-CMM maturity and week-over-week metrics dashboard to the Maester report.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param(
        [Parameter(Mandatory)]
        [pscustomobject[]] $DomainScores,

        [Parameter()]
        [AllowNull()]
        [pscustomobject] $LogMetrics,

        [Parameter()]
        [AllowNull()]
        [pscustomobject] $AlertMetrics,

        [Parameter()]
        [AllowEmptyCollection()]
        [pscustomobject[]] $History = @(),

        [Parameter()]
        [int] $TargetLevel = 3
    )

    if (-not [bool](Get-MtSetting -Name 'SocCmm.EmbedDashboard' -Default $true)) { return }
    if (-not (Get-Command -Name Add-MtReportAttachment -ErrorAction Ignore)) { return }

    $domainRows = foreach ($d in $DomainScores) {
        $scoreText = if ($null -ne $d.Score) { '{0:N1} / 5.0' -f $d.Score } else { 'Not attested' }
        $pct = if ($null -ne $d.Score) { [math]::Min(100, [math]::Round(($d.Score / 5.0) * 100, 0)) } else { 0 }
        $badge = if ($null -eq $d.Score) { 'pending' } elseif ($d.Score -ge $TargetLevel) { 'pass' } else { 'warn' }
        $safeDomain = [System.Net.WebUtility]::HtmlEncode([string]$d.Domain)
        $safeMode = [System.Net.WebUtility]::HtmlEncode([string]$d.Mode)
        $safeBasis = [System.Net.WebUtility]::HtmlEncode([string]$d.Basis)
        "<tr><td><strong>$safeDomain</strong></td><td>$safeMode</td><td><div class='bar'><div class='fill $badge' style='width:${pct}%'></div></div></td><td>$scoreText</td><td>$safeBasis</td></tr>"
    }

    $kpiCards = @()
    if ($LogMetrics) {
        $logSign = if ($LogMetrics.DeltaPct -gt 0) { '+' } else { '' }
        $kpiCards += "<div class='card'><div class='label'>Billable Logs (7d)</div><div class='val'>$($LogMetrics.ThisWeekGB) GB</div><div class='sub'>Prev 7d: $($LogMetrics.LastWeekGB) GB ($logSign$($LogMetrics.DeltaPct)%)</div></div>"
    }
    if ($AlertMetrics) {
        $alertSign = if ($AlertMetrics.AlertDeltaPct -gt 0) { '+' } else { '' }
        $kpiCards += "<div class='card'><div class='label'>Security Alerts (7d)</div><div class='val'>$($AlertMetrics.ThisWeek.TotalAlerts)</div><div class='sub'>Prev 7d: $($AlertMetrics.LastWeek.TotalAlerts) ($alertSign$($AlertMetrics.AlertDeltaPct)%)</div></div>"
        $kpiCards += "<div class='card'><div class='label'>Incidents / Backlog</div><div class='val'>$($AlertMetrics.ThisWeek.TotalIncidents) / $($AlertMetrics.ThisWeek.OpenBacklog)</div><div class='sub'>Closed: $($AlertMetrics.ThisWeek.ClosedIncidents) &bull; FPR: $($AlertMetrics.ThisWeek.FalsePositivePct)%</div></div>"
        $kpiCards += "<div class='card'><div class='label'>Median MTTA / MTTR</div><div class='val'>$($AlertMetrics.ThisWeek.MedianMttaMinutes)m / $($AlertMetrics.ThisWeek.MedianMttrMinutes)m</div><div class='sub'>Automation rate: $($AlertMetrics.ThisWeek.AutomationRatePct)%</div></div>"
    }

    $historyHtml = ''
    if ($History -and $History.Count -gt 0) {
        $hRows = foreach ($h in $History) {
            $safeWeek = [System.Net.WebUtility]::HtmlEncode([string]$h.week)
            $gb = if ($h.logs) { "$($h.logs.thisWeekGB) GB" } else { '-' }
            $al = if ($h.alerts) { $h.alerts.totalAlerts } else { '-' }
            $inc = if ($h.alerts) { $h.alerts.totalIncidents } else { '-' }
            $fpr = if ($h.alerts) { "$($h.alerts.falsePositivePct)%" } else { '-' }
            $mtta = if ($h.alerts) { "$($h.alerts.medianMttaMinutes)m" } else { '-' }
            $mat = if ($h.maturity -and $null -ne $h.maturity.overallScore) { '{0:N2}' -f $h.maturity.overallScore } else { '-' }
            "<tr><td>$safeWeek</td><td>$gb</td><td>$al</td><td>$inc</td><td>$fpr</td><td>$mtta</td><td>$mat</td></tr>"
        }
        $historyHtml = @"
<h2>Multi-Week Trend</h2>
<table>
<thead><tr><th>ISO Week</th><th>Logs Ingested</th><th>Alerts</th><th>Incidents</th><th>FPR</th><th>Median MTTA</th><th>SOC-CMM</th></tr></thead>
<tbody>$($hRows -join '')</tbody>
</table>
"@
    }

    $html = @"
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8" />
<title>SOC-CMM &amp; Weekly Metrics</title>
<style>
  body { font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif; margin: 24px; color: #1f2937; background: #f9fafb; }
  h1 { margin: 0 0 6px; font-size: 22px; }
  h2 { margin: 24px 0 10px; font-size: 16px; }
  .meta { color: #6b7280; font-size: 13px; margin-bottom: 18px; }
  .grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(200px, 1fr)); gap: 12px; margin-bottom: 20px; }
  .card { background: #fff; border: 1px solid #e5e7eb; border-radius: 8px; padding: 14px; }
  .label { font-size: 12px; color: #6b7280; text-transform: uppercase; letter-spacing: .03em; }
  .val { font-size: 24px; font-weight: 700; margin: 4px 0; }
  .sub { font-size: 12px; color: #4b5563; }
  table { width: 100%; border-collapse: collapse; background: #fff; border: 1px solid #e5e7eb; border-radius: 8px; overflow: hidden; }
  th, td { text-align: left; padding: 10px 12px; border-bottom: 1px solid #e5e7eb; font-size: 13px; }
  th { background: #f3f4f6; font-weight: 600; }
  .bar { width: 140px; height: 10px; background: #e5e7eb; border-radius: 5px; overflow: hidden; }
  .fill { height: 100%; border-radius: 5px; }
  .fill.pass { background: #10b981; }
  .fill.warn { background: #f59e0b; }
  .fill.pending { background: #9ca3af; }
</style>
</head>
<body>
  <h1>SOC Operations &amp; SOC-CMM Maturity Dashboard</h1>
  <div class="meta">Generated $([datetime]::UtcNow.ToString('yyyy-MM-dd HH:mm')) UTC &bull; Target SOC-CMM Maturity Level: $TargetLevel.0 / 5.0</div>
  <div class="grid">$($kpiCards -join '')</div>
  <h2>SOC-CMM Maturity by Domain</h2>
  <table>
    <thead><tr><th>Domain</th><th>Evaluation Mode</th><th>Progress</th><th>Score</th><th>Evidence Basis</th></tr></thead>
    <tbody>$($domainRows -join '')</tbody>
  </table>
  $historyHtml
</body>
</html>
"@

    Add-MtReportAttachment -Name 'SOC-CMM & Weekly Metrics' -Content $html -ContentType 'text/html'
}
