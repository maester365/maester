function Update-MtSocMetricsHistory {
    <#
    .SYNOPSIS
    Optionally saves the current ISO-week SOC metrics snapshot to SocCmm.HistoryPath and returns recent weekly snapshots.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([object[]])]
    param(
        [Parameter()]
        [AllowNull()]
        [pscustomobject] $LogMetrics,

        [Parameter()]
        [AllowNull()]
        [pscustomobject] $AlertMetrics,

        [Parameter()]
        [AllowNull()]
        [pscustomobject] $MaturitySummary,

        [Parameter()]
        [int] $MaxWeeks = 12
    )

    $historyPath = [string](Get-MtSetting -Name 'SocCmm.HistoryPath' -Default '')
    if ([string]::IsNullOrWhiteSpace($historyPath)) {
        return @()
    }

    if (-not (Test-Path -LiteralPath $historyPath -PathType Container)) {
        $null = New-Item -ItemType Directory -Path $historyPath -Force
    }

    $now = [datetime]::UtcNow
    $isoYear = [System.Globalization.ISOWeek]::GetYear($now)
    $isoWeek = [System.Globalization.ISOWeek]::GetWeekOfYear($now)
    $weekKey = '{0:D4}-W{1:D2}' -f $isoYear, $isoWeek
    $snapshotFile = Join-Path -Path $historyPath -ChildPath "soc-snapshot-$weekKey.json"

    $existing = $null
    if (Test-Path -LiteralPath $snapshotFile -PathType Leaf) {
        try {
            $existing = Get-Content -LiteralPath $snapshotFile -Raw -Encoding utf8 | ConvertFrom-Json -Depth 10
        } catch {
            Write-Verbose "Could not read existing SOC snapshot ${snapshotFile}: $($_.Exception.Message)"
        }
    }

    $snapshot = [ordered]@{
        week        = $weekKey
        recordedUtc = $now.ToString('o')
        logs        = if ($LogMetrics) {
            [ordered]@{
                thisWeekGB      = $LogMetrics.ThisWeekGB
                lastWeekGB      = $LogMetrics.LastWeekGB
                deltaPct        = $LogMetrics.DeltaPct
                thisWeekEntries = $LogMetrics.ThisWeekEntries
                tableCount      = $LogMetrics.TableCount
            }
        } elseif ($existing -and $existing.PSObject.Properties['logs']) {
            $existing.logs
        } else {
            $null
        }
        alerts      = if ($AlertMetrics) {
            [ordered]@{
                totalAlerts       = $AlertMetrics.ThisWeek.TotalAlerts
                highAlerts        = $AlertMetrics.ThisWeek.HighAlerts
                totalIncidents    = $AlertMetrics.ThisWeek.TotalIncidents
                closedIncidents   = $AlertMetrics.ThisWeek.ClosedIncidents
                openBacklog       = $AlertMetrics.ThisWeek.OpenBacklog
                falsePositivePct  = $AlertMetrics.ThisWeek.FalsePositivePct
                medianMttaMinutes = $AlertMetrics.ThisWeek.MedianMttaMinutes
                medianMttrMinutes = $AlertMetrics.ThisWeek.MedianMttrMinutes
                automationRatePct = $AlertMetrics.ThisWeek.AutomationRatePct
            }
        } elseif ($existing -and $existing.PSObject.Properties['alerts']) {
            $existing.alerts
        } else {
            $null
        }
        maturity    = if ($MaturitySummary) {
            $MaturitySummary
        } elseif ($existing -and $existing.PSObject.Properties['maturity']) {
            $existing.maturity
        } else {
            $null
        }
    }

    if ($PSCmdlet.ShouldProcess($snapshotFile, 'Write weekly SOC metrics snapshot')) {
        $snapshot | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $snapshotFile -Encoding utf8NoBOM
    }

    $files = @(Get-ChildItem -LiteralPath $historyPath -Filter 'soc-snapshot-*.json' -File | Sort-Object Name -Descending | Select-Object -First $MaxWeeks)
    $history = [System.Collections.Generic.List[pscustomobject]]::new()
    foreach ($file in ($files | Sort-Object Name)) {
        try {
            $history.Add((Get-Content -LiteralPath $file.FullName -Raw -Encoding utf8 | ConvertFrom-Json -Depth 10))
        } catch {
            Write-Verbose "Skipping unreadable snapshot $($file.FullName): $($_.Exception.Message)"
        }
    }

    return $history.ToArray()
}
