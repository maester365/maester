function Test-MtSocSentinelAnalyticsRules {
    <#
    .SYNOPSIS
    Checks that Microsoft Sentinel has active analytics rules covering key MITRE ATT&CK tactics.

    .DESCRIPTION
    Queries Microsoft Sentinel alertRules via ARM and validates that scheduled, NRT, Fusion, or ML analytics rules
    are enabled and span at least SocCmm.MinMitreTactics distinct MITRE ATT&CK tactics.
    #>
    [MaesterTest(
        Id                 = 'SOC.1003',
        Title              = 'Microsoft Sentinel has enabled analytics rules covering core MITRE ATT&CK tactics.',
        Product            = 'azure',
        Feature            = 'sentinel',
        Area               = 'logging-and-detection',
        ResourceType       = 'Policy',
        Severity           = 'High',
        UserImpact         = 'Low',
        ImplementationCost = 'Medium',
        Mitre              = 'None',
        Control            = 'nist-800-53-r5:SI-4',
        Service            = 'Azure',
        Permission         = 'Azure:Role:Microsoft Sentinel Reader',
        Tag                = ('SOC-CMM', 'SOC-CMM-Technology', 'Sentinel'),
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

    $rules = Invoke-MtSocSentinelRequest -Workspace $workspace -RelativePath 'alertRules'
    if ($null -eq $rules) {
        Add-MtTestResultDetail -SkippedBecause NotAuthorized
        return $null
    }

    $minTactics = [int](Get-MtSetting -Name 'SocCmm.MinMitreTactics' -Default 6)
    $allRules = @($rules)
    $enabledRules = @($allRules | Where-Object { $_.properties -and $_.properties.enabled -eq $true })
    $disabledRules = $allRules.Count - $enabledRules.Count

    $tacticSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $byKind = @{}
    foreach ($rule in $enabledRules) {
        $kind = if ($rule.kind) { [string]$rule.kind } else { 'Unknown' }
        $byKind[$kind] = $(if ($byKind.ContainsKey($kind)) { $byKind[$kind] + 1 } else { 1 })
        foreach ($tactic in @($rule.properties.tactics | Where-Object { $_ })) {
            $null = $tacticSet.Add([string]$tactic)
        }
    }

    $tacticsSorted = @($tacticSet | Sort-Object)
    $passed = ($enabledRules.Count -gt 0) -and ($tacticsSorted.Count -ge $minTactics)

    $kindSummary = if ($byKind.Count -gt 0) {
        ($byKind.GetEnumerator() | Sort-Object Name | ForEach-Object { "$($_.Key): $($_.Value)" }) -join ', '
    } else {
        'None'
    }

    $md = "| Metric | Value |`n| --- | --- |`n"
    $md += "| Enabled analytics rules | **$($enabledRules.Count)** (disabled: $disabledRules) |`n"
    $md += "| Enabled rule types | $kindSummary |`n"
    $md += "| Distinct MITRE ATT&CK tactics covered | **$($tacticsSorted.Count)** (minimum: $minTactics) |`n"
    $md += "| Covered tactics | $(if ($tacticsSorted.Count -gt 0) { $tacticsSorted -join ', ' } else { 'None' }) |"

    if ($passed) {
        Add-MtTestResultDetail -Result "Well done. Microsoft Sentinel has **$($enabledRules.Count)** enabled analytics rules spanning **$($tacticsSorted.Count)** MITRE ATT&CK tactics.`n`n$md"
    } else {
        Add-MtTestResultDetail -Result "Microsoft Sentinel analytics coverage is below baseline (**$($enabledRules.Count)** enabled rules, **$($tacticsSorted.Count)** of **$minTactics** required MITRE ATT&CK tactics).`n`n$md"
    }

    return $passed
}
