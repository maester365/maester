function Test-MtSocDefenderXdrIntegration {
    <#
    .SYNOPSIS
    Checks that Microsoft Defender XDR is connected to Microsoft Sentinel with incident synchronization enabled.

    .DESCRIPTION
    Verifies that the MicrosoftThreatProtection (Microsoft Defender XDR) data connector is active in Microsoft
    Sentinel with bi-directional incident sync, and confirms Defender XDR incidents are readable via Microsoft Graph.
    #>
    [MaesterTest(
        Id                 = 'SOC.1007',
        Title              = 'Microsoft Defender XDR is integrated with Microsoft Sentinel with incident sync enabled.',
        Product            = 'defender',
        RelatedProduct     = 'azure',
        Feature            = 'tenant-settings',
        Area               = 'logging-and-detection',
        ResourceType       = 'Connector',
        Severity           = 'High',
        UserImpact         = 'Low',
        ImplementationCost = 'Low',
        Mitre              = 'T1685',
        Control            = 'nist-800-53-r5:SI-4',
        Service            = ('Azure', 'Graph'),
        Permission         = ('Azure:Role:Microsoft Sentinel Reader', 'Graph:Scope:SecurityIncident.Read.All'),
        Tag                = ('SOC-CMM', 'SOC-CMM-Technology', 'SOC-CMM-Services', 'Defender', 'Sentinel'),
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

    $connectors = Invoke-MtSocSentinelRequest -Workspace $workspace -RelativePath 'dataConnectors'
    if ($null -eq $connectors) {
        Add-MtTestResultDetail -SkippedBecause NotAuthorized
        return $null
    }

    $xdrConnector = @($connectors | Where-Object {
            $_.kind -in @('MicrosoftThreatProtection', 'MicrosoftDefenderXDR')
        }) | Select-Object -First 1

    $incidentsSyncEnabled = $false
    if ($xdrConnector -and $xdrConnector.properties -and $xdrConnector.properties.dataTypes) {
        $incType = $xdrConnector.properties.dataTypes.PSObject.Properties['incidents']
        if ($incType -and $incType.Value -and $incType.Value.state -eq 'Enabled') {
            $incidentsSyncEnabled = $true
        }
    }

    $graphIncidentsReadable = $false
    $recentGraphIncidents = 0
    try {
        $graphResponse = Invoke-MtGraphRequest -RelativeUri 'security/incidents?$top=5' -ApiVersion 'v1.0'
        if ($null -ne $graphResponse) {
            $graphIncidentsReadable = $true
            $recentGraphIncidents = @($graphResponse).Count
        }
    } catch {
        Write-Verbose "Could not query Graph security/incidents: $($_.Exception.Message)"
    }

    $passed = $incidentsSyncEnabled
    $md = "| Check | Status | Details |`n| --- | --- | --- |`n"
    $md += "| Sentinel Defender XDR connector | $(if ($xdrConnector) { '✅ Connected' } else { '❌ Not connected' }) | $(if ($xdrConnector) { $xdrConnector.kind } else { 'Connector not found' }) |`n"
    $md += "| Bi-directional incident sync | $(if ($incidentsSyncEnabled) { '✅ Enabled' } else { '❌ Disabled' }) | Synchronizes Defender XDR alerts & incidents with Sentinel |`n"
    $md += "| Graph Security Incidents API | $(if ($graphIncidentsReadable) { '✅ Accessible' } else { '⚠️ Not accessible' }) | Sampled $recentGraphIncidents recent Defender XDR incident(s) |"

    if ($passed) {
        Add-MtTestResultDetail -Result "Well done. Microsoft Defender XDR is connected to Microsoft Sentinel with incident synchronization enabled.`n`n$md"
    } else {
        Add-MtTestResultDetail -Result "Microsoft Defender XDR incident synchronization with Microsoft Sentinel is not enabled.`n`n$md"
    }

    return $passed
}
