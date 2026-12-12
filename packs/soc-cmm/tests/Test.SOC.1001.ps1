function Test-MtSocSentinelLogIngestion {
    <#
    .SYNOPSIS
    Checks that Microsoft Sentinel is provisioned and required log tables are actively ingesting data.

    .DESCRIPTION
    Resolves the Microsoft Sentinel workspace and queries the Usage table over the past 7 days to verify
    that every required log source ingested events within the configured freshness window.
    #>
    [MaesterTest(
        Id                 = 'SOC.1001',
        Title              = 'Microsoft Sentinel workspace is provisioned and required log sources are actively ingesting.',
        Product            = 'azure',
        Feature            = 'sentinel',
        Area               = 'logging-and-detection',
        ResourceType       = 'Connector',
        Severity           = 'High',
        UserImpact         = 'Low',
        ImplementationCost = 'Medium',
        Mitre              = 'T1685.002',
        Control            = 'nist-800-53-r5:AU-6',
        Service            = 'Azure',
        Permission         = ('Azure:Role:Log Analytics Reader', 'Azure:Role:Microsoft Sentinel Reader'),
        Tag                = ('SOC-CMM', 'SOC-CMM-Technology', 'Sentinel'),
        Author             = 'jusso-dev'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $workspace = Get-MtSocWorkspace
    if (-not $workspace) {
        Add-MtTestResultDetail -Result 'No Microsoft Sentinel workspace was discovered or configured. Deploy Microsoft Sentinel or set `SocCmm.WorkspaceId` in `maester-config.json`.'
        return $false
    }

    $rawTables = Get-MtSetting -Name 'SocCmm.RequiredTables' -Default @('SigninLogs', 'AuditLogs', 'SecurityAlert', 'SecurityIncident', 'AzureActivity')
    $requiredTables = @($rawTables | ForEach-Object { $_ } | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) } | ForEach-Object { [string]$_ })
    $maxStaleHours = [int](Get-MtSetting -Name 'SocCmm.MaxStaleHours' -Default 24)

    $quotedTables = ($requiredTables | ForEach-Object { "'$($_ -replace "'", "''")'" }) -join ', '
    $kql = @"
Usage
| where TimeGenerated >= ago(7d) and DataType in ($quotedTables)
| summarize LastSeen = max(TimeGenerated), VolumeGB = round(sum(Quantity) / 1000.0, 2) by DataType
"@

    $rows = @(Invoke-MtSocLogAnalyticsQuery -WorkspaceId $workspace.WorkspaceId -Query $kql -Timespan 'P7D')
    $byTable = @{}
    foreach ($r in $rows) {
        $byTable[[string]$r.DataType] = $r
    }

    $cutoff = [datetime]::UtcNow.AddHours(-$maxStaleHours)
    $staleOrMissing = [System.Collections.Generic.List[string]]::new()
    $md = [System.Collections.Generic.List[string]]::new()
    $md.Add('| Table | Last Ingested (UTC) | 7d Volume (GB) | Status |')
    $md.Add('| --- | --- | ---: | --- |')

    foreach ($table in $requiredTables) {
        $safeTable = Get-MtSocSafeMarkdown $table
        if ($byTable.ContainsKey($table) -and $byTable[$table].LastSeen) {
            $seenTime = [datetime]::MinValue
            $parsed = [datetime]::TryParse(
                [string]$byTable[$table].LastSeen,
                [cultureinfo]::InvariantCulture,
                [System.Globalization.DateTimeStyles]::AssumeUniversal -bor [System.Globalization.DateTimeStyles]::AdjustToUniversal,
                [ref]$seenTime
            )
            $gb = [math]::Round([double]$byTable[$table].VolumeGB, 2)
            if ($parsed -and $seenTime -ge $cutoff) {
                $md.Add("| ``$safeTable`` | $($seenTime.ToString('yyyy-MM-dd HH:mm')) | $gb | ✅ Active |")
            } else {
                $staleOrMissing.Add($table)
                $seenText = if ($parsed) { $seenTime.ToString('yyyy-MM-dd HH:mm') } else { [string]$byTable[$table].LastSeen }
                $md.Add("| ``$safeTable`` | $seenText | $gb | ❌ Stale (>$($maxStaleHours)h) |")
            }
        } else {
            $staleOrMissing.Add($table)
            $md.Add("| ``$safeTable`` | Never (7d) | 0.00 | ❌ Missing |")
        }
    }

    $wsName = Get-MtSocSafeMarkdown $workspace.WorkspaceName
    if ($staleOrMissing.Count -eq 0) {
        Add-MtTestResultDetail -Result ("Well done. Workspace **$wsName** ingested all $($requiredTables.Count) required log tables within the last ${maxStaleHours}h.`n`n" + ($md -join "`n"))
        return $true
    }

    Add-MtTestResultDetail -Result ("Workspace **$wsName** has $($staleOrMissing.Count) missing or stale required table(s): $($staleOrMissing -join ', ').`n`n" + ($md -join "`n"))
    return $false
}
