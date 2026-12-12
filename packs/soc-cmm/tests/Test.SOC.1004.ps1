function Test-MtSocSentinelAutomationRules {
    <#
    .SYNOPSIS
    Checks that Microsoft Sentinel has active SOAR automation rules configured for incident triage or playbook execution.

    .DESCRIPTION
    Queries Microsoft Sentinel automationRules via ARM and checks that at least one enabled automation rule
    exists with active triage actions or Logic App playbooks.
    #>
    [MaesterTest(
        Id                 = 'SOC.1004',
        Title              = 'Microsoft Sentinel has active automation rules and SOAR playbooks configured.',
        Product            = 'azure',
        Feature            = 'sentinel',
        Area               = 'logging-and-detection',
        ResourceType       = 'Policy',
        Severity           = 'Medium',
        UserImpact         = 'Low',
        ImplementationCost = 'Medium',
        Mitre              = 'None',
        Control            = 'nist-800-53-r5:IR-4',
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

    $rules = Invoke-MtSocSentinelRequest -Workspace $workspace -RelativePath 'automationRules'
    if ($null -eq $rules) {
        Add-MtTestResultDetail -SkippedBecause NotAuthorized
        return $null
    }

    $allRules = @($rules)
    $enabled = @($allRules | Where-Object {
            $_.properties -and $_.properties.triggeringLogic -and $_.properties.triggeringLogic.isEnabled -eq $true
        })
    $withPlaybook = @($enabled | Where-Object {
            @($_.properties.actions | Where-Object { $_.actionType -eq 'RunPlaybook' }).Count -gt 0
        })

    $passed = $enabled.Count -gt 0
    $md = "| Metric | Count |`n| --- | ---: |`n"
    $md += "| Total automation rules | $($allRules.Count) |`n"
    $md += "| Enabled automation rules | **$($enabled.Count)** |`n"
    $md += "| Enabled rules invoking SOAR playbooks | **$($withPlaybook.Count)** |"

    if ($passed -and $withPlaybook.Count -gt 0) {
        Add-MtTestResultDetail -Result "Well done. Microsoft Sentinel has **$($enabled.Count)** enabled automation rule(s), including **$($withPlaybook.Count)** invoking SOAR playbooks.`n`n$md"
    } elseif ($passed) {
        Add-MtTestResultDetail -Result "Microsoft Sentinel has **$($enabled.Count)** enabled automation rule(s) for triage, though none currently invoke a Logic App playbook. Consider adding automated enrichment or containment playbooks for High-severity incidents.`n`n$md"
    } else {
        Add-MtTestResultDetail -Result "No enabled Microsoft Sentinel automation rules were found. Automated triage and SOAR playbooks are required to reduce MTTA/MTTR and reach SOC-CMM Technology Level 3–4.`n`n$md"
    }

    return $passed
}
