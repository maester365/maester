function Test-MtSentinelThreatIntelligenceAndUeba {
    <#
    .SYNOPSIS
    Checks that Microsoft Sentinel workspaces have UEBA and Threat Intelligence connectors enabled.

    .DESCRIPTION
    Queries Microsoft Sentinel settings (kind = Ueba) and dataConnectors (ThreatIntelligence*) for each
    discovered workspace, skipping with NotAuthorized if either endpoint is unauthorized.
    #>
    [MaesterTest(
        Id                 = 'MT.1299',
        Title              = 'Microsoft Sentinel should have Entity Behavior Analytics (UEBA) and Threat Intelligence connectors enabled',
        Product            = 'azure',
        Feature            = 'sentinel',
        Area               = 'logging-and-detection',
        ResourceType       = 'AzureResource',
        Severity           = 'Medium',
        UserImpact         = 'Low',
        ImplementationCost = 'Medium',
        Mitre              = 'T1078.004',
        Control            = 'nist-800-53-r5:SI-4',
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
    $md.Add('| Workspace | UEBA | Threat Intelligence | Status |')
    $md.Add('| --- | --- | --- | --- |')

    foreach ($ws in $workspaces) {
        $settingsResp = Invoke-MtSentinelRequest -Workspace $ws -RelativePath 'settings'
        $connectorsResp = Invoke-MtSentinelRequest -Workspace $ws -RelativePath 'dataConnectors'

        if (-not $settingsResp.Authorized -or -not $connectorsResp.Authorized) {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized
            return $null
        }

        $uebaSetting = @($settingsResp.Items | Where-Object { $_.kind -eq 'Ueba' }) | Select-Object -First 1
        $uebaSources = @($(if ($uebaSetting -and $uebaSetting.properties -and $uebaSetting.properties.dataSources) { $uebaSetting.properties.dataSources }))
        $uebaEnabled = $uebaSources.Count -gt 0

        $tiConnectors = @($connectorsResp.Items | Where-Object {
                $_.kind -match 'ThreatIntelligence' -and
                $_.properties -and $_.properties.dataTypes -and
                (@($_.properties.dataTypes.PSObject.Properties.Value | Where-Object { $_.state -eq 'Enabled' }).Count -gt 0)
            })
        $tiEnabled = $tiConnectors.Count -gt 0

        $wsOk = $uebaEnabled -and $tiEnabled
        if (-not $wsOk) {
            $failingWorkspaces.Add($ws.WorkspaceName)
        }

        $wsName = Get-MtSafeMarkdown $ws.WorkspaceName
        $uebaText = if ($uebaEnabled) { '✅ Enabled (' + ($uebaSources -join ', ') + ')' } else { '❌ Disabled' }
        $tiText = if ($tiEnabled) { '✅ Enabled (' + (($tiConnectors.kind | Sort-Object -Unique) -join ', ') + ')' } else { '❌ Missing' }
        $md.Add("| $wsName | $uebaText | $tiText | $(if ($wsOk) { '✅ Compliant' } else { '❌ Incomplete' }) |")
    }

    $passed = $failingWorkspaces.Count -eq 0
    if ($passed) {
        Add-MtTestResultDetail -Result ("Well done. All $($workspaces.Count) Microsoft Sentinel workspace(s) have both UEBA and Threat Intelligence connectors enabled.`n`n" + ($md -join "`n"))
    } else {
        Add-MtTestResultDetail -Result ("Microsoft Sentinel UEBA or Threat Intelligence connectors are not enabled on workspace(s): $($failingWorkspaces -join ', ').`n`n" + ($md -join "`n"))
    }

    return $passed
}
