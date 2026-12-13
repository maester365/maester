function Test-MtSentinelLogRetention {
    <#
    .SYNOPSIS
    Checks that Microsoft Sentinel workspaces and core security tables retain interactive logs for at least 90 days.

    .DESCRIPTION
    Discovers all Microsoft Sentinel-onboarded Log Analytics workspaces via Azure Resource Graph and verifies
    that each workspace's default interactive retention and the effective retention of core security tables
    (accounting for table-specific overrides) meet the minimum retention period.
    #>
    [MaesterTest(
        Id                 = 'MT.1290',
        Title              = 'Microsoft Sentinel workspaces and security tables should retain interactive logs for at least 90 days',
        Product            = 'azure',
        Feature            = 'sentinel',
        Area               = 'data-protection',
        ResourceType       = 'AzureResource',
        Severity           = 'Medium',
        UserImpact         = 'Low',
        ImplementationCost = 'Low',
        Mitre              = 'T1685.002',
        Control            = 'nist-800-53-r5:AU-11',
        Service            = 'Azure',
        Permission         = 'Azure:Role:Log Analytics Reader',
        Lifecycle          = 'Preview',
        Author             = 'jusso-dev'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Minimum interactive log retention period, in days, for Sentinel workspaces and security tables.
        [ValidateRange(30, 730)]
        [int] $MinimumRetentionDays = 90,

        # Security tables checked for table-level retention overrides shorter than the workspace default.
        [string[]] $SecurityTables = @('SigninLogs', 'AuditLogs', 'SecurityAlert', 'SecurityIncident', 'AzureActivity')
    )

    $workspaces = @(Get-MtSentinelWorkspace)
    if ($workspaces.Count -eq 0) {
        Add-MtTestResultDetail -SkippedBecause NotApplicable
        return $null
    }

    $findings = [System.Collections.Generic.List[string]]::new()
    $md = [System.Collections.Generic.List[string]]::new()
    $md.Add('| Workspace | Scope / Table | Effective Retention | Inheritance | Status |')
    $md.Add('| --- | --- | ---: | --- | --- |')

    foreach ($ws in $workspaces) {
        $wsName = Get-MtSafeMarkdown $ws.WorkspaceName
        $wsDays = $ws.RetentionInDays
        $wsOk = ($null -ne $wsDays) -and ($wsDays -ge $MinimumRetentionDays)
        if (-not $wsOk) {
            $findings.Add("$($ws.WorkspaceName) workspace default ($wsDays days)")
        }
        $wsDaysText = if ($null -ne $wsDays) { "$wsDays days" } else { 'Unknown' }
        $md.Add("| $wsName | Workspace default | $wsDaysText | Default | $(if ($wsOk) { '✅ Compliant' } else { "❌ Below $MinimumRetentionDays days" }) |")

        $tableRetention = Get-MtLogAnalyticsTableRetention -Workspace $ws
        if (-not $tableRetention.Authorized) {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized
            return $null
        }

        foreach ($tableName in $SecurityTables) {
            if (-not $tableRetention.Tables.ContainsKey($tableName)) { continue }
            $tInfo = $tableRetention.Tables[$tableName]
            $eff = $tInfo.EffectiveDays
            $tOk = ($null -ne $eff) -and ($eff -ge $MinimumRetentionDays)
            if (-not $tOk -and -not $tInfo.IsInherited) {
                $findings.Add("$($ws.WorkspaceName)/$tableName ($eff days)")
            }
            if (-not $tInfo.IsInherited) {
                $safeTable = Get-MtSafeMarkdown $tableName
                $md.Add("| $wsName | ``$safeTable`` | $eff days | Table override | $(if ($tOk) { '✅ Compliant' } else { "❌ Below $MinimumRetentionDays days" }) |")
            }
        }
    }

    $passed = $findings.Count -eq 0
    if ($passed) {
        Add-MtTestResultDetail -Result ("Well done. All $($workspaces.Count) Microsoft Sentinel workspace(s) and checked security tables retain interactive logs for at least **$MinimumRetentionDays days**.`n`n" + ($md -join "`n"))
    } else {
        Add-MtTestResultDetail -Result ("One or more Microsoft Sentinel workspaces or security table overrides retain interactive logs for fewer than **$MinimumRetentionDays days**: $($findings -join ', ').`n`n" + ($md -join "`n"))
    }

    return $passed
}
