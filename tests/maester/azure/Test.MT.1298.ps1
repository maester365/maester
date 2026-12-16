function Test-MtSentinelAutomationRuleEnabled {
    <#
    .SYNOPSIS
    Checks that Microsoft Sentinel workspaces have at least one enabled automation rule configured.

    .DESCRIPTION
    Queries all pages of Microsoft Sentinel automationRules for each discovered workspace and verifies
    that automated triage or SOAR playbook execution is enabled.
    #>
    [MaesterTest(
        Id                 = 'MT.1298',
        Title              = 'Microsoft Sentinel should have at least one enabled automation rule',
        Product            = 'azure',
        Feature            = 'sentinel',
        Area               = 'logging-and-detection',
        ResourceType       = 'AzureResource',
        Severity           = 'Low',
        UserImpact         = 'Low',
        ImplementationCost = 'Medium',
        Mitre              = 'None',
        Control            = 'nist-800-53-r5:IR-4',
        Service            = 'Azure',
        Permission         = 'Azure:Role:Microsoft Sentinel Reader',
        Lifecycle          = 'Preview',
        Author             = 'jusso-dev'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $workspaces = @(Get-MtSentinelWorkspace)
    if ($workspaces.Count -eq 0) {
        Add-MtTestResultDetail -SkippedBecause NotApplicable
        return $null
    }

    $failingWorkspaces = [System.Collections.Generic.List[string]]::new()
    $md = [System.Collections.Generic.List[string]]::new()
    $md.Add('| Workspace | Total Rules | Enabled Rules | Rules With Playbooks | Status |')
    $md.Add('| --- | ---: | ---: | ---: | --- |')

    foreach ($ws in $workspaces) {
        $resp = Invoke-MtSentinelRequest -Workspace $ws -RelativePath 'automationRules'
        if (-not $resp.Authorized) {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized
            return $null
        }

        $allRules = @($resp.Items)
        $enabled = @($allRules | Where-Object {
                $_.properties -and $_.properties.triggeringLogic -and $_.properties.triggeringLogic.isEnabled -eq $true
            })
        $withPlaybook = @($enabled | Where-Object {
                @($_.properties.actions | Where-Object { $_.actionType -eq 'RunPlaybook' }).Count -gt 0
            })

        $wsOk = $enabled.Count -gt 0
        if (-not $wsOk) {
            $failingWorkspaces.Add($ws.WorkspaceName)
        }
        $wsName = Get-MtSafeMarkdown $ws.WorkspaceName
        $md.Add("| $wsName | $($allRules.Count) | $($enabled.Count) | $($withPlaybook.Count) | $(if ($wsOk) { '✅ Enabled' } else { '❌ None enabled' }) |")
    }

    $passed = $failingWorkspaces.Count -eq 0
    if ($passed) {
        Add-MtTestResultDetail -Result ("Well done. All $($workspaces.Count) Microsoft Sentinel workspace(s) have enabled automation rules.`n`n" + ($md -join "`n"))
    } else {
        Add-MtTestResultDetail -Result ("No enabled Microsoft Sentinel automation rules were found on workspace(s): $($failingWorkspaces -join ', ').`n`n" + ($md -join "`n"))
    }

    return $passed
}
