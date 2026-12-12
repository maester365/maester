function Test-MtSocIncidentHygieneAndAutomation {
    <#
    .SYNOPSIS
    Checks that closed SOC incidents are properly classified and that SOAR automation handles a meaningful share of incidents.

    .DESCRIPTION
    Evaluates the past 7 days of SecurityIncident telemetry for incident classification completeness
    (SocCmm.MinIncidentClassifiedPct) and automation/playbook handling rate (SocCmm.MinAutomationRatePct),
    providing objective operational evidence for SOC-CMM Process and Services maturity.
    #>
    [MaesterTest(
        Id                 = 'SOC.2003',
        Title              = 'SOC closed incidents are consistently classified and supported by SOAR automation.',
        Product            = 'azure',
        RelatedProduct     = 'defender',
        Feature            = 'sentinel',
        Area               = 'logging-and-detection',
        ResourceType       = 'Tenant',
        Severity           = 'Low',
        UserImpact         = 'Low',
        ImplementationCost = 'Low',
        Mitre              = 'None',
        Control            = 'nist-800-53-r5:IR-4',
        Service            = 'Azure',
        Permission         = 'Azure:Role:Log Analytics Reader',
        Tag                = ('SOC-CMM', 'SOC-CMM-Process', 'SOC-CMM-Services', 'WeeklyMetrics'),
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

    $minClassified = [int](Get-MtSetting -Name 'SocCmm.MinIncidentClassifiedPct' -Default 90)
    $minAutoRate = [int](Get-MtSetting -Name 'SocCmm.MinAutomationRatePct' -Default 10)

    $metrics = Get-MtSocAlertMetric -WorkspaceId $workspace.WorkspaceId
    $tw = $metrics.ThisWeek

    if ($tw.TotalIncidents -eq 0) {
        Add-MtTestResultDetail -SkippedBecause NotApplicable
        return $null
    }

    $hygieneOk = ($tw.ClosedIncidents -eq 0) -or ($tw.ClassifiedPct -ge $minClassified)
    $autoOk = $tw.AutomationRatePct -ge $minAutoRate
    $passed = $hygieneOk -and $autoOk

    $md = "| Hygiene / Automation Metric | This Week (7d) | Target | Status |`n| --- | ---: | ---: | --- |`n"
    $md += "| Closed incidents explicitly classified | **$($tw.ClassifiedPct)%** ($($tw.ClassifiedClosed)/$($tw.ClosedIncidents)) | >= $($minClassified)% | $(if ($hygieneOk) { '✅ Met' } else { '❌ Below target' }) |`n"
    $md += "| Incidents with assigned owner | **$($tw.OwnedPct)%** ($($tw.OwnedIncidents)/$($tw.TotalIncidents)) | Informational | ℹ️ Tracked |`n"
    $md += "| Incidents handled/enriched by automation | **$($tw.AutomationRatePct)%** ($($tw.AutomatedIncidents)/$($tw.TotalIncidents)) | >= $($minAutoRate)% | $(if ($autoOk) { '✅ Met' } else { '❌ Below target' }) |"

    if ($passed) {
        Add-MtTestResultDetail -Result "Well done. Incident classification hygiene (**$($tw.ClassifiedPct)%**) and SOAR automation coverage (**$($tw.AutomationRatePct)%**) met targets this week.`n`n$md"
    } else {
        Add-MtTestResultDetail -Result "Incident handling hygiene or SOAR automation coverage fell below target this week.`n`n$md"
    }

    return $passed
}
