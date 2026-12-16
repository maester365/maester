function Test-MtSentinelRepositoryDeployment {
    <#
    .SYNOPSIS
    Checks that Microsoft Sentinel workspaces use Repositories (source control) with healthy deployments.

    .DESCRIPTION
    Queries Microsoft Sentinel sourceControls for each discovered workspace and verifies that at least one
    repository connection is configured and that each connection's lastDeploymentInfo.deployment reports
    an empty initial state, In_Progress, or Completed with a Success deploymentResult.
    #>
    [MaesterTest(
        Id                 = 'MT.1294',
        Title              = 'Microsoft Sentinel repositories should be configured with healthy deployments',
        Product            = 'azure',
        Feature            = 'sentinel',
        Area               = 'engineering-systems',
        ResourceType       = 'Repository',
        Severity           = 'Low',
        UserImpact         = 'Low',
        ImplementationCost = 'Medium',
        Mitre              = 'None',
        Control            = 'nist-800-53-r5:CM-3',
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

    $unhealthy = [System.Collections.Generic.List[string]]::new()
    $md = [System.Collections.Generic.List[string]]::new()
    $md.Add('| Workspace | Connection | Repository Type | Deployment State | Deployment Result | Status |')
    $md.Add('| --- | --- | --- | --- | --- | --- |')

    foreach ($ws in $workspaces) {
        $resp = Invoke-MtSentinelRequest -Workspace $ws -RelativePath 'sourceControls'
        if (-not $resp.Authorized) {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized
            return $null
        }

        $wsName = Get-MtSafeMarkdown $ws.WorkspaceName
        $repos = @($resp.Items)
        if ($repos.Count -eq 0) {
            $unhealthy.Add("$($ws.WorkspaceName) (no repositories connected)")
            $md.Add("| $wsName | None | - | - | - | ❌ Not configured |")
            continue
        }

        foreach ($r in $repos) {
            $connName = Get-MtSafeMarkdown $(if ($r.properties -and $r.properties.displayName) { [string]$r.properties.displayName } else { [string]$r.name })
            $repoType = Get-MtSafeMarkdown $(if ($r.properties) { [string]$r.properties.repoType } else { '' })
            $deployment = if ($r.properties -and $r.properties.lastDeploymentInfo) { $r.properties.lastDeploymentInfo.deployment } else { $null }
            $state = if ($deployment -and $deployment.PSObject.Properties['deploymentState']) { [string]$deployment.deploymentState } else { '' }
            $result = if ($deployment -and $deployment.PSObject.Properties['deploymentResult']) { [string]$deployment.deploymentResult } else { '' }
            $ok = $state -eq '' -or $state -eq 'In_Progress' -or ($state -eq 'Completed' -and $result -eq 'Success')
            if (-not $ok) {
                $unhealthy.Add("$($ws.WorkspaceName)/$connName ($state / $result)")
            }
            $stateText = if ($state) { Get-MtSafeMarkdown $state } else { 'Not yet deployed' }
            $resultText = if ($result) { Get-MtSafeMarkdown $result } else { '-' }
            $md.Add("| $wsName | $connName | $repoType | $stateText | $resultText | $(if ($ok) { '✅ Healthy' } else { '❌ Unhealthy' }) |")
        }
    }

    $passed = $unhealthy.Count -eq 0
    if ($passed) {
        Add-MtTestResultDetail -Result ("Well done. All $($workspaces.Count) Microsoft Sentinel workspace(s) have connected source-control repositories in a healthy deployment state.`n`n" + ($md -join "`n"))
    } else {
        Add-MtTestResultDetail -Result ("Microsoft Sentinel repository issues found: $($unhealthy -join ', ').`n`n" + ($md -join "`n"))
    }

    return $passed
}
