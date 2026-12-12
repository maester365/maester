function Test-MtSocSentinelRepositories {
    <#
    .SYNOPSIS
    Checks that Microsoft Sentinel uses Repositories (source control / CI-CD) for detection-as-code management.

    .DESCRIPTION
    Queries Microsoft Sentinel sourceControls via ARM to verify that analytics rules, playbooks, or workbooks
    are managed via version-controlled GitHub or Azure DevOps repositories with healthy deployments.
    #>
    [MaesterTest(
        Id                 = 'SOC.1006',
        Title              = 'Microsoft Sentinel uses Repositories (detection-as-code) with healthy deployments.',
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
        Tag                = ('SOC-CMM', 'SOC-CMM-Process', 'Sentinel'),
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

    $repos = Invoke-MtSocSentinelRequest -Workspace $workspace -RelativePath 'sourceControls'
    if ($null -eq $repos) {
        Add-MtTestResultDetail -SkippedBecause NotAuthorized
        return $null
    }

    $repoList = @($repos)
    if ($repoList.Count -eq 0) {
        Add-MtTestResultDetail -Result 'No Microsoft Sentinel Repository (source control) connections are configured. Manage detections, automation rules, and workbooks via GitHub or Azure DevOps to establish repeatable detection engineering CI/CD (SOC-CMM Process Level 4).'
        return $false
    }

    $healthy = @($repoList | Where-Object {
            $state = if ($_.properties -and $_.properties.lastDeploymentInfo) { [string]$_.properties.lastDeploymentInfo.deploymentState } else { '' }
            $state -eq '' -or $state -match '^(Succeeded|Completed|In_Progress)$'
        })

    $md = [System.Collections.Generic.List[string]]::new()
    $md.Add('| Connection | Repository Type | Branch | Last Deployment State |')
    $md.Add('| --- | --- | --- | --- |')
    foreach ($r in $repoList) {
        $name = Get-MtSocSafeMarkdown $(if ($r.properties.displayName) { [string]$r.properties.displayName } else { [string]$r.name })
        $repoType = Get-MtSocSafeMarkdown ([string]$r.properties.repoType)
        $branch = Get-MtSocSafeMarkdown $(if ($r.properties.repository) { [string]$r.properties.repository.branch } else { '' })
        $state = if ($r.properties.lastDeploymentInfo) { [string]$r.properties.lastDeploymentInfo.deploymentState } else { 'Unknown' }
        $md.Add("| $name | $repoType | $branch | $state |")
    }

    $passed = $healthy.Count -eq $repoList.Count
    if ($passed) {
        Add-MtTestResultDetail -Result ("Well done. Microsoft Sentinel has **$($repoList.Count)** connected source-control repository(ies) in a healthy deployment state.`n`n" + ($md -join "`n"))
    } else {
        Add-MtTestResultDetail -Result ("One or more Microsoft Sentinel Repository connections reported a failed deployment.`n`n" + ($md -join "`n"))
    }

    return $passed
}
