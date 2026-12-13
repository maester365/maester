function Test-MtSentinelAnalyticsRuleCoverage {
    <#
    .SYNOPSIS
    Checks that Microsoft Sentinel workspaces have enabled analytics rules covering core MITRE ATT&CK tactics.

    .DESCRIPTION
    Queries all pages of Microsoft Sentinel alertRules for each discovered workspace and verifies that
    enabled analytics rules span at least MinimumMitreTactics distinct MITRE ATT&CK tactics.
    #>
    [MaesterTest(
        Id                 = 'MT.1291',
        Title              = 'Microsoft Sentinel should have enabled analytics rules covering core MITRE ATT&CK tactics',
        Product            = 'azure',
        Feature            = 'sentinel',
        Area               = 'logging-and-detection',
        ResourceType       = 'AzureResource',
        Severity           = 'Medium',
        UserImpact         = 'Low',
        ImplementationCost = 'Medium',
        Mitre              = 'None',
        Control            = 'nist-800-53-r5:SI-4',
        Service            = 'Azure',
        Permission         = 'Azure:Role:Microsoft Sentinel Reader',
        Lifecycle          = 'Preview',
        Author             = 'jusso-dev'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Minimum number of distinct MITRE ATT&CK tactics covered by enabled analytics rules per workspace.
        [ValidateRange(1, 14)]
        [int] $MinimumMitreTactics = 6
    )

    $workspaces = @(Get-MtSentinelWorkspace)
    if ($workspaces.Count -eq 0) {
        Add-MtTestResultDetail -SkippedBecause NotApplicable
        return $null
    }

    $failingWorkspaces = [System.Collections.Generic.List[string]]::new()
    $md = [System.Collections.Generic.List[string]]::new()
    $md.Add('| Workspace | Enabled Rules | Disabled Rules | MITRE Tactics Covered | Status |')
    $md.Add('| --- | ---: | ---: | ---: | --- |')

    foreach ($ws in $workspaces) {
        $resp = Invoke-MtSentinelRequest -Workspace $ws -RelativePath 'alertRules'
        if (-not $resp.Authorized) {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized
            return $null
        }

        $allRules = @($resp.Items)
        $enabledRules = @($allRules | Where-Object { $_.properties -and $_.properties.enabled -eq $true })
        $disabledCount = $allRules.Count - $enabledRules.Count

        $tacticSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($rule in $enabledRules) {
            foreach ($tactic in @($rule.properties.tactics | Where-Object { $_ })) {
                $null = $tacticSet.Add([string]$tactic)
            }
        }

        $wsOk = ($enabledRules.Count -gt 0) -and ($tacticSet.Count -ge $MinimumMitreTactics)
        if (-not $wsOk) {
            $failingWorkspaces.Add($ws.WorkspaceName)
        }
        $wsName = Get-MtSafeMarkdown $ws.WorkspaceName
        $md.Add("| $wsName | $($enabledRules.Count) | $disabledCount | $($tacticSet.Count) / $MinimumMitreTactics | $(if ($wsOk) { '✅ Compliant' } else { '❌ Below baseline' }) |")
    }

    $passed = $failingWorkspaces.Count -eq 0
    if ($passed) {
        Add-MtTestResultDetail -Result ("Well done. All $($workspaces.Count) Microsoft Sentinel workspace(s) have enabled analytics rules covering at least **$MinimumMitreTactics** MITRE ATT&CK tactics.`n`n" + ($md -join "`n"))
    } else {
        Add-MtTestResultDetail -Result ("Microsoft Sentinel analytics rule coverage is below **$MinimumMitreTactics** MITRE ATT&CK tactics on workspace(s): $($failingWorkspaces -join ', ').`n`n" + ($md -join "`n"))
    }

    return $passed
}
