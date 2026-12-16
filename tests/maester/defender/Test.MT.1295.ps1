function Test-MtDefenderXdrSentinelSync {
    <#
    .SYNOPSIS
    Checks that Microsoft Defender XDR is integrated with Microsoft Sentinel with incident synchronization enabled.

    .DESCRIPTION
    Checks all discovered Microsoft Sentinel workspaces for an active MicrosoftThreatProtection or
    MicrosoftDefenderXDR data connector with bi-directional incident synchronization enabled.
    #>
    [MaesterTest(
        Id                 = 'MT.1295',
        Title              = 'Microsoft Defender XDR should be integrated with Microsoft Sentinel with incident synchronization enabled',
        Product            = 'defender',
        RelatedProduct     = 'azure',
        Feature            = 'tenant-settings',
        Area               = 'logging-and-detection',
        ResourceType       = 'Connector',
        Severity           = 'Medium',
        UserImpact         = 'Low',
        ImplementationCost = 'Low',
        Mitre              = 'T1685',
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

    $syncedAny = $false
    $md = [System.Collections.Generic.List[string]]::new()
    $md.Add('| Workspace | Defender XDR Connector | Incident Sync | Status |')
    $md.Add('| --- | --- | --- | --- |')

    foreach ($ws in $workspaces) {
        $resp = Invoke-MtSentinelRequest -Workspace $ws -RelativePath 'dataConnectors'
        if (-not $resp.Authorized) {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized
            return $null
        }

        $xdrConnector = @($resp.Items | Where-Object {
                $_.kind -in @('MicrosoftThreatProtection', 'MicrosoftDefenderXDR')
            }) | Select-Object -First 1

        $incidentsSync = $false
        if ($xdrConnector -and $xdrConnector.properties -and $xdrConnector.properties.dataTypes) {
            $incProp = $xdrConnector.properties.dataTypes.PSObject.Properties['incidents']
            if ($incProp -and $incProp.Value -and $incProp.Value.state -eq 'Enabled') {
                $incidentsSync = $true
                $syncedAny = $true
            }
        }

        $wsName = Get-MtSafeMarkdown $ws.WorkspaceName
        $connText = if ($xdrConnector) { $xdrConnector.kind } else { 'Not connected' }
        $syncText = if ($incidentsSync) { 'Enabled' } else { 'Disabled' }
        $md.Add("| $wsName | $connText | $syncText | $(if ($incidentsSync) { '✅ Synced' } else { '❌ Not synced' }) |")
    }

    if ($syncedAny) {
        Add-MtTestResultDetail -Result ("Well done. Microsoft Defender XDR is integrated with Microsoft Sentinel with bi-directional incident synchronization enabled.`n`n" + ($md -join "`n"))
    } else {
        Add-MtTestResultDetail -Result ("No Microsoft Sentinel workspace has Microsoft Defender XDR bi-directional incident synchronization enabled.`n`n" + ($md -join "`n"))
    }

    return $syncedAny
}
